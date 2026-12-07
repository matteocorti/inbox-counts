import Foundation

@main
struct Tests {
    @MainActor
    static func main() throws {
        func expect(_ condition: Bool) { precondition(condition) }
        func version(_ value: String) -> ReleaseVersion { ReleaseVersion(value)! }
        precondition(version("v1.2") == version("1.2.0"))
        precondition(version("1.10") > version("1.9"))
        precondition(version("2") > version("1.99.99"))
        for invalid in ["", "v", "1..2", "-1.2", "1.2-beta", "1.2.3.4", "99999999999999999999999999", "1.٢"] {
            precondition(ReleaseVersion(invalid) == nil, invalid)
        }
        let checksum = "sha256:" + String(repeating: "a", count: 64)
        let download = URL(string: "https://github.com/matteocorti/inbox-counts/releases/download/v1.2/Inbox-Counts.zip")!
        let asset = AppRelease.Asset(name: "Inbox-Counts.zip", browser_download_url: download, digest: checksum)
        func release(_ tag: String = "v1.2", draft: Bool = false, prerelease: Bool = false,
                     assets: [AppRelease.Asset] = [asset]) -> AppRelease {
            AppRelease(tag_name: tag, draft: draft, prerelease: prerelease, assets: assets)
        }
        expect(try release().update(after: "1.1")?.name == "Inbox-Counts.zip")
        expect(try release().update(after: "1.2") == nil)
        expect(try release().update(after: "1.3") == nil)
        expect(try release(draft: true).update(after: "1.1") == nil)
        expect(try release(prerelease: true).update(after: "1.1") == nil)
        func rejects(_ release: AppRelease) {
            do {
                _ = try release.update(after: "1.1")
                preconditionFailure("Expected invalid release to be rejected")
            } catch { }
        }
        rejects(release(assets: []))
        rejects(release("v1.2-rc1"))
        rejects(release(assets: [.init(name: "Inbox-Counts.zip", browser_download_url: download, digest: nil)]))
        rejects(release(assets: [.init(name: "Inbox-Counts.zip", browser_download_url: download, digest: "sha256:bad")]))
        rejects(release(assets: [.init(name: "Inbox-Counts.zip", browser_download_url: URL(string: "https://example.org/app.zip")!, digest: checksum)]))
        let suite = "InboxCountsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        precondition(settings.refreshInterval == 300)
        var changes = 0
        settings.onRefreshIntervalChange = { changes += 1 }
        settings.refreshInterval = 60
        precondition(changes == 1)
        precondition(AppSettings(defaults: defaults).refreshInterval == 60)
        settings.refreshInterval = 0
        precondition(AppSettings(defaults: defaults).refreshInterval == 0)
        defaults.set(-1, forKey: "refreshInterval")
        precondition(AppSettings(defaults: defaults).refreshInterval == 300)
        print("Passed release selection, version comparison, and refresh settings tests.")
    }
}
