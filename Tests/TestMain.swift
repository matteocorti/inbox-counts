import Foundation
import AppKit
import SwiftUI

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
        // Color choices survive relaunch and retain their source mapping.
        precondition(!settings.colorMenuBarNumbers)
        var appearanceChanges = 0
        settings.onAppearanceChange = { appearanceChanges += 1 }
        settings.mailColor = Color(.sRGB, red: 0.8, green: 0.2, blue: 0.1)
        settings.outlookColor = Color(.sRGB, red: 0.1, green: 0.6, blue: 0.9)
        settings.colorMenuBarNumbers = true
        precondition(appearanceChanges == 3)
        let restored = AppSettings(defaults: defaults)
        precondition(restored.colorMenuBarNumbers)
        func rgb(_ color: Color) -> NSColor { NSColor(color).usingColorSpace(.sRGB)! }
        precondition(abs(rgb(restored.color(for: .mail)).redComponent - 0.8) < 0.001)
        precondition(abs(rgb(restored.color(for: .outlook)).blueComponent - 0.9) < 0.001)
        let title = restored.menuBarTitle(["12", "34*"])
        precondition(title.string == "12 · 34*")
        precondition((title.attribute(.foregroundColor, at: 0, effectiveRange: nil) as! NSColor) == NSColor(restored.mailColor))
        precondition((title.attribute(.foregroundColor, at: 5, effectiveRange: nil) as! NSColor) == NSColor(restored.outlookColor))
        precondition((title.attribute(.foregroundColor, at: 3, effectiveRange: nil) as! NSColor) == .labelColor)
        let unavailable = restored.menuBarTitle(["–", "34"])
        precondition((unavailable.attribute(.foregroundColor, at: 0, effectiveRange: nil) as! NSColor) == .labelColor)
        restored.colorMenuBarNumbers = false
        let neutral = restored.menuBarTitle(["12", "34"])
        precondition((neutral.attribute(.foregroundColor, at: 0, effectiveRange: nil) as! NSColor) == .labelColor)
        precondition(!AppSettings(defaults: defaults).colorMenuBarNumbers)
        settings.mailColor = Color(nsColor: NSColor(displayP3Red: 1, green: 0, blue: 0, alpha: 1))
        precondition(rgb(AppSettings(defaults: defaults).mailColor).redComponent > 0.99)
        settings.resetColors()
        precondition(settings.mailColor == .indigo && settings.outlookColor == .teal)
        for invalid: [Double] in [[1, 0], [-1, 0, 0], [0, 2, 0]] {
            defaults.set(invalid, forKey: "mailColor")
            precondition(AppSettings(defaults: defaults).mailColor == .indigo)
        }
        print("Passed release selection, version comparison, refresh settings, color persistence, and menu bar color tests.")
    }
}
