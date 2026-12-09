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
        precondition(!settings.showTotal)
        settings.showTotal = true
        precondition(AppSettings(defaults: defaults).showTotal)
        settings.showTotal = false
        precondition(!AppSettings(defaults: defaults).showTotal)
        let sharedFolder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: sharedFolder) }
        let secondSuite = suite + "-second"
        let secondDefaults = UserDefaults(suiteName: secondSuite)!
        defer { secondDefaults.removePersistentDomain(forName: secondSuite) }
        let second = AppSettings(defaults: secondDefaults)
        settings.mailName = "Home"
        settings.outlookName = "Work"
        settings.mailColor = .red
        settings.outlookColor = .green
        settings.refreshInterval = 60
        settings.showTotal = true
        settings.colorMenuBarNumbers = true
        settings.historyRange = .week
        settings.setWorkInbox(["username": "shared@example.invalid"])
        settings.syncUsingICloudByDefault(drive: sharedFolder)
        precondition(settings.syncFolder == nil)
        try! FileManager.default.createDirectory(at: sharedFolder, withIntermediateDirectories: true)
        settings.syncUsingICloudByDefault(drive: sharedFolder)
        precondition(settings.syncFolder != nil)
        second.mailName = "Old local name"
        second.syncUsingICloudByDefault(drive: sharedFolder)
        precondition(second.mailName == "Home" && second.outlookName == "Work")
        precondition(second.refreshInterval == 60 && second.historyRange == .week)
        precondition(second.showTotal && second.colorMenuBarNumbers)
        precondition(rgb(second.mailColor).redComponent > 0.75 && rgb(second.outlookColor).greenComponent > 0.75)
        precondition(second.workInbox == ["username": "shared@example.invalid"])
        settings.showTotal = false
        second.refreshInterval = 600
        second.setWorkInbox([:])
        settings.sync()
        second.sync()
        settings.sync(skipWorkInbox: true)
        second.sync()
        precondition(settings.workInbox == ["username": "shared@example.invalid"])
        settings.sync()
        precondition(!second.showTotal && settings.refreshInterval == 600 && settings.workInbox == [:])
        second.disableSync()
        settings.mailName = "New name"
        settings.sync()
        let reopened = AppSettings(defaults: secondDefaults)
        reopened.syncUsingICloudByDefault(drive: sharedFolder)
        precondition(reopened.syncFolder == nil && reopened.mailName == "Home")
        settings.disableSync()
        settings.mailName = ""
        settings.outlookName = ""
        let first = History.hour(of: Date(timeIntervalSince1970: 1_700_000_000))
        func sample(_ source: InboxSource, _ hour: Int, _ count: Int) -> InboxSample {
            InboxSample(source: source, hour: first.addingTimeInterval(Double(hour) * 3600), count: count)
        }
        let last = first.addingTimeInterval(4 * 3600)
        let samples = [sample(.outlook, 4, 6), sample(.mail, 0, 10), sample(.outlook, 0, 20),
                       sample(.mail, 1, 0), sample(.outlook, 1, 0), sample(.mail, 2, 50),
                       sample(.mail, 3, 2), sample(.outlook, 3, 3), sample(.mail, 4, 4),
                       sample(.mail, -1, 100), sample(.outlook, -1, 100),
                       sample(.mail, 5, 100), sample(.outlook, 5, 100)]
        let totals = History.totals(samples, from: first, through: last)
        precondition(totals.map(\.count) == [30, 0, 5, 10])
        precondition(totals.map(\.hour) == [0, 1, 3, 4].map { first.addingTimeInterval(Double($0) * 3600) })
        precondition(History.totals([], from: first, through: last).isEmpty)
        precondition(History.totals([sample(.mail, 0, 10)], from: first, through: last).isEmpty)
        for invalid in [[sample(.mail, 0, Int.max), sample(.outlook, 0, 1)],
                        [sample(.mail, 0, -1), sample(.outlook, 0, 1)],
                        [sample(.mail, 0, 1), sample(.mail, 0, 2)],
                        [sample(.mail, 0, 1), sample(.mail, 0, 2), sample(.outlook, 0, 3)]] {
            precondition(History.totals(invalid, from: first, through: last).isEmpty)
        }
        precondition(settings.displayName(for: .mail) == "Apple Mail")
        precondition(settings.displayName(for: .outlook) == "Outlook")
        var nameChanges = 0
        settings.onAppearanceChange = { nameChanges += 1 }
        settings.mailName = "  Personal 📬  "
        settings.outlookName = "Work"
        precondition(nameChanges == 2)
        precondition(settings.displayName(for: .mail) == "Personal 📬")
        let named = AppSettings(defaults: defaults)
        precondition(named.displayName(for: .mail) == "Personal 📬")
        precondition(named.displayName(for: .outlook) == "Work")
        settings.mailName = "Total"
        settings.outlookName = "Total"
        precondition(settings.displayName(for: .mail) == settings.displayName(for: .outlook))
        precondition(InboxSource.mail.rawValue != InboxSource.outlook.rawValue)
        precondition(InboxSource.mail.rawValue != "total" && InboxSource.outlook.rawValue != "total")
        settings.mailName = " \n\t "
        settings.outlookName = ""
        precondition(settings.displayName(for: .mail) == "Apple Mail")
        precondition(settings.displayName(for: .outlook) == "Outlook")
        settings.mailName = "Personal\nInbox"
        precondition(settings.displayName(for: .mail) == "Personal Inbox")
        // A fixed viewport fits each display; detail expansion cannot grow it.
        for screen in [CGRect(x: 0, y: 0, width: 1440, height: 875),
                       CGRect(x: -1280, y: 100, width: 1280, height: 650),
                       CGRect(x: 1440, y: -900, width: 800, height: 500)] {
            let size = PopoverLayout.contentSize(in: screen)
            precondition(size.width <= screen.width - 32 && size.height <= screen.height - 32)
            for origin in [CGPoint(x: screen.maxX, y: screen.maxY),
                           CGPoint(x: screen.minX - 500, y: screen.minY - 500)] {
                let frame = CGRect(origin: origin, size: size)
                let constrained = PopoverLayout.constrainedFrame(frame, within: screen)
                precondition(screen.insetBy(dx: 8, dy: 8).contains(constrained))
                precondition(constrained.size == size)
                precondition(PopoverLayout.constrainedFrame(constrained, within: screen) == constrained)
            }
            let oversized = CGRect(x: screen.minX, y: screen.minY, width: 2000, height: 2000)
            precondition(screen.contains(PopoverLayout.constrainedFrame(oversized, within: screen)))
        }
        print("Passed existing feature tests and popover bounds tests for small, offset, and multiple displays.")
    }
}
