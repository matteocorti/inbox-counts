import Foundation

/// Stable numeric release tags only; prereleases never replace a stable install.
struct ReleaseVersion: Comparable {
    let parts: [Int]

    init?(_ value: String) {
        let value = value.hasPrefix("v") ? String(value.dropFirst()) : value
        let fields = value.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(fields.count), fields.allSatisfy({
            !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } && Int($0) != nil
        }) else { return nil }
        parts = fields.map { Int($0)! } + Array(repeating: 0, count: 3 - fields.count)
    }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.parts.lexicographicallyPrecedes(rhs.parts) }
}

struct AppRelease: Decodable {
    struct Asset: Decodable {
        let name: String
        let browser_download_url: URL
        let digest: String?
    }
    let tag_name: String
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]

    func update(after current: String) throws -> Asset? {
        guard !draft, !prerelease else { return nil }
        guard let installed = ReleaseVersion(current), let version = ReleaseVersion(tag_name) else {
            throw CountError("The release has an unsupported version number.")
        }
        guard version > installed else { return nil }
        guard let asset = assets.first(where: { $0.name == "Inbox-Counts.zip" }),
              asset.browser_download_url.scheme == "https",
              asset.browser_download_url.host == "github.com",
              asset.browser_download_url.path.hasPrefix("/matteocorti/inbox-counts/releases/download/") else {
            throw CountError("Release \(tag_name) has no Inbox-Counts.zip app download yet. Try again later or view the release.")
        }
        guard let digest = asset.digest, digest.hasPrefix("sha256:"),
              digest.count == 71, digest.dropFirst(7).allSatisfy({ $0.isHexDigit && $0.isASCII }) else {
            throw CountError("The release download has no valid SHA-256 checksum. View the release or try again later.")
        }
        return asset
    }
}
