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
            await prepareAndLaunchServer()
            startPolling()
        }
    }

    func retry() {
        stop()
        DispatchQueue.main.async {
            self.onStatusChange?(.starting)
        }
        start()
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        if let process = process, process.isRunning {
            process.terminate()
        }
        process = nil
    }

    private func resolveBackendSourceDir() -> URL {
        if let envPath = ProcessInfo.processInfo.environment["RILL_BACKEND_DIR"],
           FileManager.default.fileExists(atPath: envPath) {
            return URL(fileURLWithPath: envPath)
        }

        // 1. Sibling `backend/` next to the `.app` bundle (repo/dev layout)
        let bundleDir = Bundle.main.bundleURL.deletingLastPathComponent()
        let siblingBackend = bundleDir.appendingPathComponent("backend")
        if FileManager.default.fileExists(atPath: siblingBackend.appendingPathComponent("server.py").path) {
            return siblingBackend
        }

        // 2. Bundled `Contents/Resources/backend` (standalone `.dmg` / `/Applications/Rill.app`)
        if let resBackend = Bundle.main.resourceURL?.appendingPathComponent("backend"),
           FileManager.default.fileExists(atPath: resBackend.appendingPathComponent("server.py").path) {
            return resBackend
        }

        return URL(fileURLWithPath: "/Users/soulpredator/.gemini/antigravity/scratch/rill/backend")
    }

    private func appSupportDir() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Rill", isDirectory: true)
    }

    private func prepareAndLaunchServer() async {
        let sourceDir = resolveBackendSourceDir()
        let serverURL = sourceDir.appendingPathComponent("server.py")

        guard FileManager.default.fileExists(atPath: serverURL.path) else {
            await MainActor.run {
                self.onStatusChange?(.error("Voice engine files missing"))
            }
            return
        }

        // Prefer existing local .venv next to server.py (dev mode), otherwise use ~/Library/Application Support/Rill/.venv
        let siblingVenvPython = sourceDir.appendingPathComponent(".venv/bin/python")
        let workDir: URL
        let pythonURL: URL

        if FileManager.default.fileExists(atPath: siblingVenvPython.path) {
            workDir = sourceDir
            pythonURL = siblingVenvPython
        } else {
            let supportDir = appSupportDir()
            let supportBackend = supportDir.appendingPathComponent("backend", isDirectory: true)
            let supportVenvPython = supportBackend.appendingPathComponent(".venv/bin/python")

            try? FileManager.default.createDirectory(at: supportBackend, withIntermediateDirectories: true)

            // Keep server.py & pyproject.toml synced from the app bundle
            for filename in ["server.py", "pyproject.toml", "uv.lock"] {
                let src = sourceDir.appendingPathComponent(filename)
                let dst = supportBackend.appendingPathComponent(filename)
                if FileManager.default.fileExists(atPath: src.path) {
                    try? FileManager.default.removeItem(at: dst)
                    try? FileManager.default.copyItem(at: src, to: dst)
                }
            }

            if !FileManager.default.fileExists(atPath: supportVenvPython.path) {
                await MainActor.run {
                    self.onStatusChange?(.loading("Setting up Local AI runtime (first run)..."))
                }
                let ok = await bootstrapEnvironment(in: supportBackend)
                if !ok {
                    await MainActor.run {
                        self.onStatusChange?(.error("Could not finish setup — check internet connection and click Retry."))
                    }
                    return
                }
            }

            workDir = supportBackend
            pythonURL = supportVenvPython
        }

        launchServerProcess(
            pythonURL: pythonURL,
            serverURL: workDir.appendingPathComponent("server.py"),
            workDir: workDir
        )
    }

    private func findUvPath() -> String? {
        let uvCandidates = [
            "/opt/homebrew/bin/uv",
            "/usr/local/bin/uv",
            "\(NSHomeDirectory())/.local/bin/uv",
            "\(NSHomeDirectory())/.cargo/bin/uv"
        ]
        return uvCandidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) })
    }

    private func bootstrapEnvironment(in dir: URL) async -> Bool {
        let logPath = "/tmp/rill_backend.log"
        FileManager.default.createFile(atPath: logPath, contents: nil)
        let logHandle = FileHandle(forWritingAtPath: logPath)
        logHandle?.seekToEndOfFile()

        // Zero-CLI: automatically install standalone `uv` if not already on the Mac
        var uvPath = findUvPath()
        if uvPath == nil {
            await MainActor.run {
                self.onStatusChange?(.loading("Installing local runtime..."))
            }
            let installProc = Process()
            installProc.executableURL = URL(fileURLWithPath: "/bin/sh")
            installProc.arguments = ["-c", "curl -LsSf https://astral.sh/uv/install.sh | sh"]
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(NSHomeDirectory())/.local/bin:/usr/bin:/bin"
            installProc.environment = env
            installProc.standardOutput = logHandle ?? FileHandle.nullDevice
            installProc.standardError = logHandle ?? FileHandle.nullDevice
            do {
                try installProc.run()
                installProc.waitUntilExit()
            } catch {
                return false
            }
            uvPath = findUvPath()
        }

        guard let resolvedUv = uvPath else {
            return false
        }

        await MainActor.run {
            self.onStatusChange?(.loading("Setting up Local AI packages..."))
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: resolvedUv)
        proc.arguments = ["sync", "--python", "3.11"]
        proc.currentDirectoryURL = dir
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(NSHomeDirectory())/.local/bin:\(env["PATH"] ?? "/usr/bin:/bin")"
        proc.environment = env
        proc.standardOutput = logHandle ?? FileHandle.nullDevice
        proc.standardError = logHandle ?? FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            return false
        }
    }

    private func launchServerProcess(pythonURL: URL, serverURL: URL, workDir: URL) {
        let proc = Process()
        proc.executableURL = pythonURL
        proc.arguments = [serverURL.path]
        proc.currentDirectoryURL = workDir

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
                self.onStatusChange?(.error("Failed to launch Local AI: \(error.localizedDescription)"))
            }
        }
    }

    func switchSTTEngine(multiIndic: Bool) {
        let engine = multiIndic ? "multi_indic" : "standard"
        DispatchQueue.main.async {
            self.onStatusChange?(
                .loading(multiIndic ? "Downloading Multi-Indic voice model..." : "Switching voice model...")
            )
        }
        Task {
            let url = baseURL.appendingPathComponent("switch_stt")
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["engine": engine])
            _ = try? await session.data(for: request)
            startPolling()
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
        snippets: [String: String],
        languageStyle: LanguageStyle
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
        appendField("language_style", languageStyle.rawValue)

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
