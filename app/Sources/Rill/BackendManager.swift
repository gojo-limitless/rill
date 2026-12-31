import CryptoKit
import Darwin
import Foundation
import Security

struct HealthResponse: Decodable {
    let status: String
    let stage: String
    let error: String?
    let llm_tier: String?
    let enhanced_downloaded: Bool?
    let enhanced_size_mb: Int?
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
    static var privateLogFileURL: URL {
        let base = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Logs/Rill/backend.log")
    }

    private let port: UInt16
    private let authToken: String
    private var baseURL: URL { URL(string: "http://127.0.0.1:\(port)")! }
    private var process: Process?
    private var pollTimer: Timer?
    private let session: URLSession

    private var initialLLMTier: String = "standard"
    private var initialIdleSleep: Bool = true

    var onStatusChange: ((EngineStatus) -> Void)?
    var onAddonInfoChange: ((String, Bool, Int) -> Void)?

    init() {
        self.port = BackendManager.pickEphemeralPort()
        self.authToken = BackendManager.generateAuthToken()

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 120
        self.session = URLSession(configuration: config)
    }

    private static func generateAuthToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    private static func pickEphemeralPort() -> UInt16 {
        let sock = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard sock >= 0 else { return 8765 }
        defer { Darwin.close(sock) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindResult = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else { return 8765 }

        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.getsockname(sock, $0, &len)
            }
        }
        guard nameResult == 0 else { return 8765 }
        return UInt16(bigEndian: addr.sin_port)
    }

    static func openPrivateLogFileHandle() -> FileHandle? {
        let logURL = privateLogFileURL
        let dirURL = logURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(
            at: dirURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let fd = Darwin.open(
            logURL.path,
            O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW,
            0o600
        )
        guard fd >= 0 else { return nil }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    func start(initialLLMTier: String = "standard", initialIdleSleep: Bool = true) {
        self.initialLLMTier = initialLLMTier
        self.initialIdleSleep = initialIdleSleep
        Task {
            await prepareAndLaunchServer()
            startPolling()
        }
    }

    func retry() {
        stop()
        DispatchQueue.main.async {
            self.onStatusChange?(.starting)
        }
        start(initialLLMTier: initialLLMTier, initialIdleSleep: initialIdleSleep)
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        if let process = process, process.isRunning {
            process.terminate()
        }
        process = nil
    }

    private func resolveBackendSourceDir() -> URL? {
        // 1. Always prefer bundled `Contents/Resources/backend` inside the signed app bundle
        if let resBackend = Bundle.main.resourceURL?.appendingPathComponent("backend"),
           FileManager.default.fileExists(atPath: resBackend.appendingPathComponent("server.py").path) {
            return resBackend
        }

        // 2. Fallback for local `swift run` development
        let bundleDir = Bundle.main.bundleURL.deletingLastPathComponent()
        let siblingBackend = bundleDir.appendingPathComponent("backend")
        if FileManager.default.fileExists(atPath: siblingBackend.appendingPathComponent("server.py").path) {
            return siblingBackend
        }

        return nil
    }

    private func appSupportDir() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Rill", isDirectory: true)
    }

    private func prepareAndLaunchServer() async {
        guard let sourceDir = resolveBackendSourceDir() else {
            await MainActor.run {
                self.onStatusChange?(.error("Voice engine files missing"))
            }
            return
        }

        // Use private ~/Library/Application Support/Rill/backend (0700) for standalone runtime
        let supportDir = appSupportDir()
        let supportBackend = supportDir.appendingPathComponent("backend", isDirectory: true)
        let supportVenvPython = supportBackend.appendingPathComponent(".venv/bin/python")

        // Check if sibling repo .venv exists (only when running from source checkout)
        let repoSiblingVenv = Bundle.main.bundleURL
            .deletingLastPathComponent()
            .appendingPathComponent("backend/.venv/bin/python")

        let workDir: URL
        let pythonURL: URL

        if FileManager.default.fileExists(atPath: repoSiblingVenv.path),
           FileManager.default.fileExists(atPath: repoSiblingVenv.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("server.py").path) {
            workDir = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("backend")
            pythonURL = repoSiblingVenv
        } else {
            try? FileManager.default.createDirectory(
                at: supportBackend,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )

            // Sync bundled backend files into private app support directory
            for filename in ["server.py", "pyproject.toml", "uv.lock"] {
                let src = sourceDir.appendingPathComponent(filename)
                let dst = supportBackend.appendingPathComponent(filename)
                if FileManager.default.fileExists(atPath: src.path) {
                    try? FileManager.default.removeItem(at: dst)
                    try? FileManager.default.copyItem(at: src, to: dst)
                }
            }

            let stampURL = supportBackend.appendingPathComponent(".deps_stamp")
            let expectedStamp = computeDepsStamp(in: supportBackend)
            let existingStamp = try? String(contentsOf: stampURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            let venvExists = FileManager.default.fileExists(atPath: supportVenvPython.path)
            let needsSync = !venvExists || (existingStamp != expectedStamp)

            if needsSync {
                await MainActor.run {
                    let msg = venvExists ? "Updating Local AI packages..." : "Setting up Local AI runtime (first run)..."
                    self.onStatusChange?(.loading(msg))
                }
                let ok = await bootstrapEnvironment(in: supportBackend)
                if !ok {
                    await MainActor.run {
                        self.onStatusChange?(.error("Could not finish setup — check internet connection and click Retry."))
                    }
                    return
                }
                try? expectedStamp.write(to: stampURL, atomically: true, encoding: .utf8)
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

    private func computeDepsStamp(in dir: URL) -> String {
        var hasher = SHA256()
        for filename in ["pyproject.toml", "uv.lock"] {
            let fileURL = dir.appendingPathComponent(filename)
            if let data = try? Data(contentsOf: fileURL) {
                hasher.update(data: data)
            }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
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
        let logHandle = BackendManager.openPrivateLogFileHandle()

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
        // Enforce uv.lock when present for reproducible, locked dependency installs
        let hasLock = FileManager.default.fileExists(atPath: dir.appendingPathComponent("uv.lock").path)
        proc.arguments = hasLock ? ["sync", "--frozen", "--python", "3.12"] : ["sync", "--python", "3.12"]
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
        env["RILL_HOST"] = "127.0.0.1"
        env["RILL_PORT"] = "\(port)"
        env["RILL_AUTH_TOKEN"] = authToken
        env["RILL_LLM_TIER"] = initialLLMTier
        env["RILL_IDLE_UNLOAD_SECONDS"] = initialIdleSleep ? "300" : "0"
        env["RILL_PARENT_PID"] = "\(ProcessInfo.processInfo.processIdentifier)"
        proc.environment = env

        let logHandle = BackendManager.openPrivateLogFileHandle()
        proc.standardOutput = logHandle ?? FileHandle.nullDevice
        proc.standardError = logHandle ?? FileHandle.nullDevice

        do {
            try proc.run()
            self.process = proc
        } catch {
            DispatchQueue.main.async {
                self.onStatusChange?(.error("Failed to launch Local AI"))
            }
        }
    }

    private func authenticatedRequest(url: URL, method: String = "GET") -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(authToken)", forHTTPHeaderField: "Authorization")
        return req
    }

    func switchTinyASRPack(_ pack: String) {
        DispatchQueue.main.async {
            self.onStatusChange?(.loading("Loading voice pack (\(pack))..."))
        }
        Task {
            var request = authenticatedRequest(url: baseURL.appendingPathComponent("switch_stt"), method: "POST")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["pack": pack])
            _ = try? await session.data(for: request)
            startPolling()
        }
    }

    func switchWritingEngine(_ tier: WritingEngineTier) {
        self.initialLLMTier = tier.rawValue
        let stage = tier == .enhanced ? "Loading Enhanced AI (Gemma 4)..." : "Switching to Standard AI..."
        DispatchQueue.main.async {
            self.onStatusChange?(.loading(stage))
        }
        Task {
            var request = authenticatedRequest(url: baseURL.appendingPathComponent("switch_llm"), method: "POST")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["tier": tier.rawValue])
            _ = try? await session.data(for: request)
            startPolling()
        }
    }

    func redownloadWritingEngine(_ tier: WritingEngineTier) {
        self.initialLLMTier = tier.rawValue
        let stage = tier == .enhanced ? "Redownloading Enhanced AI (Gemma 4)..." : "Redownloading Standard AI..."
        DispatchQueue.main.async {
            self.onStatusChange?(.loading(stage))
        }
        Task {
            var request = authenticatedRequest(url: baseURL.appendingPathComponent("redownload_llm"), method: "POST")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["tier": tier.rawValue])
            _ = try? await session.data(for: request)
            startPolling()
        }
    }

    func setIdleSleep(enabled: Bool) {
        self.initialIdleSleep = enabled
        Task {
            var request = authenticatedRequest(url: baseURL.appendingPathComponent("set_idle_sleep"), method: "POST")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["enabled": enabled, "seconds": 300])
            _ = try? await session.data(for: request)
        }
    }

    func deleteEnhancedAddon() {
        self.initialLLMTier = WritingEngineTier.standard.rawValue
        DispatchQueue.main.async {
            self.onStatusChange?(.loading("Removing Gemma 4 add-on..."))
        }
        Task {
            var request = authenticatedRequest(url: baseURL.appendingPathComponent("delete_llm_addon"), method: "POST")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["tier": "enhanced"])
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
                            if let tier = health.llm_tier,
                               let downloaded = health.enhanced_downloaded {
                                self.onAddonInfoChange?(tier, downloaded, health.enhanced_size_mb ?? 0)
                            }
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
        var req = authenticatedRequest(url: baseURL.appendingPathComponent("health"))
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
        let boundary = "RillBoundary-\(UUID().uuidString)"
        var request = authenticatedRequest(url: baseURL.appendingPathComponent("transcribe"), method: "POST")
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
        appendField("language_style", languageStyle.backendStyle)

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
        var request = authenticatedRequest(url: baseURL.appendingPathComponent("reformat"), method: "POST")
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
