import Foundation

struct HealthResponse: Decodable {
    let status: String
    let stage: String
    let error: String?
}

struct TranscribeResponse: Decodable {
    let raw_text: String
    let text: String
    let stt_ms: Int
    let cleanup_ms: Int
    let too_short: Bool?
    let was_edit: Bool?
}

struct ReformatResponse: Decodable {
    let text: String
    let cleanup_ms: Int
}

final class BackendManager {
    private let baseURL = URL(string: "http://127.0.0.1:8765")!
    private var process: Process?
    private var pollTimer: Timer?
    private let session: URLSession

    var onStatusChange: ((EngineStatus) -> Void)?

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 120
        self.session = URLSession(configuration: config)
    }

    func start() {
        Task {
            if await checkHealthOnce() != nil {
                startPolling()
                return
            }
            launchServerProcess()
            startPolling()
        }
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        if let process = process, process.isRunning {
            process.terminate()
        }
        process = nil
    }

    private func resolveBackendDir() -> URL {
        if let envPath = ProcessInfo.processInfo.environment["RILL_BACKEND_DIR"],
           FileManager.default.fileExists(atPath: envPath) {
            return URL(fileURLWithPath: envPath)
        }

        let bundleDir = Bundle.main.bundleURL.deletingLastPathComponent()
        let siblingBackend = bundleDir.appendingPathComponent("backend")
        if FileManager.default.fileExists(atPath: siblingBackend.appendingPathComponent("server.py").path) {
            return siblingBackend
        }

        let execParent = Bundle.main.bundleURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let devBackend = execParent.appendingPathComponent("backend")
        if FileManager.default.fileExists(atPath: devBackend.appendingPathComponent("server.py").path) {
            return devBackend
        }

        return URL(fileURLWithPath: "/Users/soulpredator/.gemini/antigravity/scratch/rill/backend")
    }

    private func launchServerProcess() {
        let backendDir = resolveBackendDir()
        let pythonURL = backendDir.appendingPathComponent(".venv/bin/python")
        let serverURL = backendDir.appendingPathComponent("server.py")

        guard FileManager.default.fileExists(atPath: pythonURL.path),
              FileManager.default.fileExists(atPath: serverURL.path) else {
            DispatchQueue.main.async {
                self.onStatusChange?(.error("Backend not found at \(backendDir.path)"))
            }
            return
        }

        let proc = Process()
        proc.executableURL = pythonURL
        proc.arguments = [serverURL.path]
        proc.currentDirectoryURL = backendDir

        var env = ProcessInfo.processInfo.environment
        let existingPath = env["PATH"] ?? "/usr/bin:/bin"
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(existingPath)"
        env["PYTHONUNBUFFERED"] = "1"
        proc.environment = env

        let logPath = "/tmp/rill_backend.log"
        FileManager.default.createFile(atPath: logPath, contents: nil)
        if let logHandle = FileHandle(forWritingAtPath: logPath) {
            logHandle.seekToEndOfFile()
            proc.standardOutput = logHandle
            proc.standardError = logHandle
        } else {
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
        }

        do {
            try proc.run()
            self.process = proc
        } catch {
            DispatchQueue.main.async {
                self.onStatusChange?(.error("Failed to launch engine: \(error.localizedDescription)"))
            }
        }
    }

    private func startPolling() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.pollTimer?.invalidate()
            self.pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                guard let self = self else { return }
                Task {
                    if let health = await self.checkHealthOnce() {
                        await MainActor.run {
                            switch health.status {
                            case "ready":
                                self.onStatusChange?(.ready)
                                self.pollTimer?.invalidate()
                                self.pollTimer = nil
                            case "error":
                                self.onStatusChange?(.error(health.error ?? health.stage))
                                self.pollTimer?.invalidate()
                                self.pollTimer = nil
                            default:
                                self.onStatusChange?(.loading(health.stage))
                            }
                        }
                    }
                }
            }
        }
    }

    private func checkHealthOnce() async -> HealthResponse? {
        let url = baseURL.appendingPathComponent("health")
        var req = URLRequest(url: url)
        req.timeoutInterval = 2.0
        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return nil
            }
            return try JSONDecoder().decode(HealthResponse.self, from: data)
        } catch {
            return nil
        }
    }

    func transcribe(
        wavURL: URL,
        mode: DictationMode,
        appContext: AppContextKind,
        selectedText: String,
        vocabulary: [String],
        snippets: [String: String]
    ) async throws -> TranscribeResponse {
        let url = baseURL.appendingPathComponent("transcribe")
        let boundary = "RillBoundary-\(UUID().uuidString)"

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        let audioData = try Data(contentsOf: wavURL)
        var body = Data()

        func appendField(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }

        let vocabJSON = (try? String(data: JSONEncoder().encode(vocabulary), encoding: .utf8)) ?? "[]"
        let snippetsJSON = (try? String(data: JSONEncoder().encode(snippets), encoding: .utf8)) ?? "{}"

        appendField("mode", mode.rawValue)
        appendField("app_context", appContext.rawValue)
        appendField("selected_text", selectedText)
        appendField("vocabulary_json", vocabJSON)
        appendField("snippets_json", snippetsJSON)

        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"audio\"; filename=\"recording.wav\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(audioData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        request.httpBody = body

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "Rill.Backend", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid server response."])
        }
        guard http.statusCode == 200 else {
            let msg = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw NSError(domain: "Rill.Backend", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        return try JSONDecoder().decode(TranscribeResponse.self, from: data)
    }

    func reformat(
        rawText: String,
        mode: DictationMode,
        appContext: AppContextKind,
        vocabulary: [String]
    ) async throws -> ReformatResponse {
        let url = baseURL.appendingPathComponent("reformat")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        struct Payload: Encodable {
            let raw_text: String
            let mode: String
            let app_context: String
            let vocabulary: [String]
        }

        request.httpBody = try JSONEncoder().encode(
            Payload(
                raw_text: rawText,
                mode: mode.rawValue,
                app_context: appContext.rawValue,
                vocabulary: vocabulary
            )
        )

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw NSError(domain: "Rill.Backend", code: 2, userInfo: [NSLocalizedDescriptionKey: "Reformat failed."])
        }
        return try JSONDecoder().decode(ReformatResponse.self, from: data)
    }
}
