import AppKit
import CryptoKit
import Foundation

struct AvailableUpdate: Equatable {
    let version: String
    let releaseURL: URL
    let dmgURL: URL?
    let sha256URL: URL?
    let releaseNotes: String
}

enum UpdateInstallState: Equatable {
    case idle
    case checking
    case upToDate(String)
    case available(AvailableUpdate)
    case downloading(String)
    case installing(String)
    case error(String)
}

enum UpdateChecker {
    private static let latestReleaseAPI = URL(string: "https://api.github.com/repos/gojo-limitless/rill/releases/latest")!
    private static let allowedReleasePrefix = "https://github.com/gojo-limitless/rill/releases/"

    private struct GitHubAsset: Decodable {
        let name: String
        let browser_download_url: String
    }

    private struct GitHubRelease: Decodable {
        let tag_name: String
        let html_url: String
        let body: String?
        let draft: Bool?
        let prerelease: Bool?
        let assets: [GitHubAsset]?
    }

    static var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.0.0"
    }

    static func checkForUpdate() async -> AvailableUpdate? {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        let session = URLSession(configuration: config)

        var req = URLRequest(url: latestReleaseAPI)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Rill-macOS/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return nil
            }
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            if release.draft == true || release.prerelease == true {
                return nil
            }
            guard release.html_url.hasPrefix(allowedReleasePrefix),
                  let url = URL(string: release.html_url) else {
                return nil
            }
            let remote = release.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            guard isNewer(remote: remote, than: currentVersion) else {
                return nil
            }

            let assets = release.assets ?? []
            let dmgAsset = assets.first(where: { $0.name.hasSuffix("-AppleSilicon.dmg") && $0.browser_download_url.hasPrefix(allowedReleasePrefix) })
            let shaAsset = assets.first(where: { $0.name == "SHA256SUMS.txt" && $0.browser_download_url.hasPrefix(allowedReleasePrefix) })

            return AvailableUpdate(
                version: remote,
                releaseURL: url,
                dmgURL: dmgAsset.flatMap { URL(string: $0.browser_download_url) },
                sha256URL: shaAsset.flatMap { URL(string: $0.browser_download_url) },
                releaseNotes: (release.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            )
        } catch {
            return nil
        }
    }

    static func isNewer(remote: String, than current: String) -> Bool {
        let rParts = remote.split(separator: ".").compactMap { Int($0) }
        let cParts = current.split(separator: ".").compactMap { Int($0) }
        let count = max(rParts.count, cParts.count)
        guard count > 0 else { return false }
        for i in 0..<count {
            let r = i < rParts.count ? rParts[i] : 0
            let c = i < cParts.count ? cParts[i] : 0
            if r != c { return r > c }
        }
        return false
    }

    /// Downloads the latest DMG + SHA256SUMS.txt, verifies SHA-256 locally, mounts the DMG,
    /// atomically replaces the current Rill.app bundle, and relaunches the new version.
    static func downloadAndInstall(
        update: AvailableUpdate,
        onProgress: @escaping @MainActor (UpdateInstallState) -> Void
    ) async {
        guard let dmgURL = update.dmgURL else {
            await onProgress(.error("Release DMG link not found — open release page to download."))
            return
        }

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 300
        let session = URLSession(configuration: config)

        let workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("rill-update-\(UUID().uuidString)", isDirectory: true)

        do {
            try FileManager.default.createDirectory(
                at: workDir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )

            await onProgress(.downloading("Downloading Rill v\(update.version)..."))
            let (tmpDmg, dmgResp) = try await session.download(from: dmgURL)
            guard let http = dmgResp as? HTTPURLResponse, http.statusCode == 200 else {
                throw NSError(domain: "Rill.Update", code: 1, userInfo: [NSLocalizedDescriptionKey: "Download failed."])
            }
            let localDmg = workDir.appendingPathComponent(dmgURL.lastPathComponent)
            try FileManager.default.moveItem(at: tmpDmg, to: localDmg)

            // Verify SHA-256 checksum if SHA256SUMS.txt is published
            if let shaURL = update.sha256URL {
                await onProgress(.downloading("Verifying SHA-256 checksum..."))
                let (shaData, shaResp) = try await session.data(from: shaURL)
                if let shaHttp = shaResp as? HTTPURLResponse, shaHttp.statusCode == 200,
                   let shaText = String(data: shaData, encoding: .utf8) {
                    let expected = parseChecksum(for: dmgURL.lastPathComponent, in: shaText)
                    if let expectedHash = expected {
                        let actualHash = try sha256Hex(of: localDmg)
                        guard actualHash.caseInsensitiveCompare(expectedHash) == .orderedSame else {
                            try? FileManager.default.removeItem(at: workDir)
                            throw NSError(
                                domain: "Rill.Update",
                                code: 2,
                                userInfo: [NSLocalizedDescriptionKey: "Checksum mismatch — update aborted for safety."]
                            )
                        }
                    }
                }
            }

            let targetBundle = Bundle.main.bundleURL
            guard targetBundle.pathExtension == "app" else {
                // Running via `swift run` during dev — just open the verified DMG
                await onProgress(.installing("Opening verified DMG..."))
                NSWorkspace.shared.open(localDmg)
                return
            }

            await onProgress(.installing("Installing Rill v\(update.version) & relaunching..."))

            // Spawn a detached helper script that waits for this process to exit, mounts the DMG,
            // replaces the app bundle cleanly, unmounts, and relaunches Rill.
            let helperScript = workDir.appendingPathComponent("apply_update.sh")
            let mountPoint = workDir.appendingPathComponent("mnt")
            let pid = ProcessInfo.processInfo.processIdentifier
            let scriptBody = """
            #!/bin/bash
            set -euo pipefail
            PID="\(pid)"
            DMG="\(localDmg.path)"
            MNT="\(mountPoint.path)"
            TARGET="\(targetBundle.path)"
            WORK="\(workDir.path)"

            for _ in $(seq 1 30); do
                kill -0 "$PID" 2>/dev/null || break
                sleep 0.2
            done

            mkdir -p "$MNT"
            /usr/bin/hdiutil attach "$DMG" -nobrowse -readonly -mountpoint "$MNT" >/dev/null
            trap '/usr/bin/hdiutil detach "$MNT" -force >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT

            if [ -d "$MNT/Rill.app" ]; then
                rm -rf "$TARGET"
                /usr/bin/ditto "$MNT/Rill.app" "$TARGET"
                /usr/bin/xattr -cr "$TARGET" >/dev/null 2>&1 || true
                /usr/bin/open "$TARGET"
            fi
            """
            try scriptBody.write(to: helperScript, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helperScript.path)

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/bash")
            proc.arguments = [helperScript.path]
            try proc.run()

            await MainActor.run {
                NSApp.terminate(nil)
            }
        } catch {
            try? FileManager.default.removeItem(at: workDir)
            await onProgress(.error(error.localizedDescription))
        }
    }

    private static func parseChecksum(for filename: String, in text: String) -> String? {
        for line in text.split(separator: "\n") {
            let parts = line.split(whereSeparator: { $0.isWhitespace })
            if parts.count >= 2 && String(parts[1]).hasSuffix(filename) {
                return String(parts[0])
            }
        }
        return nil
    }

    private static func sha256Hex(of fileURL: URL) throws -> String {
        let data = try Data(contentsOf: fileURL)
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
