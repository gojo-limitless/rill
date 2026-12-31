import Foundation

struct AvailableUpdate: Equatable {
    let version: String
    let releaseURL: URL
}

enum UpdateChecker {
    private static let latestReleaseAPI = URL(string: "https://api.github.com/repos/gojo-limitless/rill/releases/latest")!
    private static let allowedPrefix = "https://github.com/gojo-limitless/rill/releases/"

    private struct GitHubRelease: Decodable {
        let tag_name: String
        let html_url: String
        let draft: Bool?
        let prerelease: Bool?
    }

    static var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.0.0"
    }

    static func checkForUpdate() async -> AvailableUpdate? {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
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
            guard release.html_url.hasPrefix(allowedPrefix),
                  let url = URL(string: release.html_url) else {
                return nil
            }
            let remote = release.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            if isNewer(remote: remote, than: currentVersion) {
                return AvailableUpdate(version: remote, releaseURL: url)
            }
            return nil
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
}
