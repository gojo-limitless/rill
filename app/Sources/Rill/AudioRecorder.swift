import AVFoundation
import Foundation

struct RecordingResult {
    let url: URL
    let duration: TimeInterval
    let peakLevel: Float
}

final class AudioRecorder {
    private var engine: AVAudioEngine?
    private var audioFile: AVAudioFile?
    private var outputURL: URL?
    private var isRecording = false
    private var startedAt: Date?
    private var peakLevel: Float = 0.0
    private let lock = NSLock()
    private var configChangeObserver: NSObjectProtocol?

    var onLevelUpdate: ((Float) -> Void)?
    var onAudioRouteInterrupted: (() -> Void)?

    deinit {
        if let obs = configChangeObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    static func requestPermission(completion: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            completion(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async { completion(granted) }
            }
        default:
            completion(false)
        }
    }

    static func cleanupOrphanedRecordings() {
        let tmpDir = FileManager.default.temporaryDirectory
        guard let files = try? FileManager.default.contentsOfDirectory(at: tmpDir, includingPropertiesForKeys: nil) else {
            return
        }
        for url in files where url.lastPathComponent.hasPrefix("rill_") && url.pathExtension == "wav" {
            try? FileManager.default.removeItem(at: url)
        }
    }

    static var isAuthorized: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }

    func start() throws -> URL {
        lock.lock()
        defer { lock.unlock() }

        if isRecording {
            if let abandoned = stopLocked() {
                try? FileManager.default.removeItem(at: abandoned.url)
            }
        }

        var engine = AVAudioEngine()
        var inputNode = engine.inputNode
        var inputFormat = inputNode.outputFormat(forBus: 0)

        // After AirPods switch or Mac wake, CoreAudio occasionally reports 0 Hz on the first read;
        // reset once and re-query before failing.
        if inputFormat.sampleRate <= 0 || inputFormat.channelCount == 0 {
            engine.stop()
            engine.reset()
            engine = AVAudioEngine()
            inputNode = engine.inputNode
            inputFormat = inputNode.outputFormat(forBus: 0)
        }

        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw NSError(
                domain: "Rill.AudioRecorder",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "No active microphone input detected."]
            )
        }

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 16_000,
            channels: 1,
            interleaved: true
        ) else {
            throw NSError(
                domain: "Rill.AudioRecorder",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Unable to create 16kHz audio format."]
            )
        }

        guard let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            throw NSError(
                domain: "Rill.AudioRecorder",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "Unable to initialize audio converter."]
            )
        }

        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("rill_\(UUID().uuidString).wav")

        let fileSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16_000.0,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]

        let audioFile = try AVAudioFile(
            forWriting: fileURL,
            settings: fileSettings,
            commonFormat: .pcmFormatInt16,
            interleaved: true
        )

        self.engine = engine
        self.audioFile = audioFile
        self.outputURL = fileURL

        let ratio = targetFormat.sampleRate / inputFormat.sampleRate

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            guard let self = self else { return }

            if let channelData = buffer.floatChannelData?[0] {
                let frames = Int(buffer.frameLength)
                var sum: Float = 0
                for i in 0..<frames {
                    let s = channelData[i]
                    sum += s * s
                }
                let rms = frames > 0 ? sqrt(sum / Float(frames)) : 0
                let normalized = min(max(rms * 6.5, 0.0), 1.0)
                self.lock.lock()
                if normalized > self.peakLevel {
                    self.peakLevel = normalized
                }
                self.lock.unlock()
                self.onLevelUpdate?(normalized)
            }

            let outCapacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
            guard let outBuffer = AVAudioPCMBuffer(
                pcmFormat: targetFormat,
                frameCapacity: outCapacity
            ) else { return }

            var error: NSError?
            var consumed = false
            let status = converter.convert(to: outBuffer, error: &error) { _, outStatus in
                if consumed {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                consumed = true
                outStatus.pointee = .haveData
                return buffer
            }

            if status != .error, outBuffer.frameLength > 0 {
                self.lock.lock()
                try? self.audioFile?.write(from: outBuffer)
                self.lock.unlock()
            }
        }

        if let obs = configChangeObserver {
            NotificationCenter.default.removeObserver(obs)
            configChangeObserver = nil
        }
        configChangeObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            self.lock.lock()
            let wasRecording = self.isRecording
            self.lock.unlock()
            if wasRecording {
                self.onAudioRouteInterrupted?()
            }
        }

        engine.prepare()
        try engine.start()
        self.startedAt = Date()
        self.peakLevel = 0.0
        self.isRecording = true
        return fileURL
    }

    func stop() -> RecordingResult? {
        lock.lock()
        defer { lock.unlock() }
        return stopLocked()
    }

    @discardableResult
    private func stopLocked() -> RecordingResult? {
        guard isRecording else { return nil }
        isRecording = false
        if let obs = configChangeObserver {
            NotificationCenter.default.removeObserver(obs)
            configChangeObserver = nil
        }
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        audioFile = nil
        let url = outputURL
        let duration = startedAt.map { Date().timeIntervalSince($0) } ?? 0
        let peak = peakLevel
        outputURL = nil
        startedAt = nil
        peakLevel = 0.0
        onLevelUpdate?(0.0)
        guard let url = url else { return nil }
        return RecordingResult(url: url, duration: duration, peakLevel: peak)
    }
}
