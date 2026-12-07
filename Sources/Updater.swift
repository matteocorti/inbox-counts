import AppKit
import CryptoKit
import Foundation

@MainActor
final class AppUpdater: ObservableObject {
    static let releasesURL = URL(string: "https://github.com/matteocorti/inbox-counts/releases")!
    let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    @Published private(set) var status = "Check GitHub for a newer release."
    @Published private(set) var busy = false
    @Published private(set) var available: AppRelease?
    private var asset: AppRelease.Asset?

    func check() {
        guard !busy else { return }
        busy = true
        available = nil
        asset = nil
        status = "Checking for updates…"
        Task {
            defer { busy = false }
            do {
                var request = URLRequest(url: URL(string: "https://api.github.com/repos/matteocorti/inbox-counts/releases/latest")!)
                request.timeoutInterval = 30
                request.cachePolicy = .reloadIgnoringLocalCacheData
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                request.setValue("Inbox-Counts/\(currentVersion)", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: request)
                if (response as? HTTPURLResponse)?.statusCode == 404 {
                    status = "No published releases are available yet."
                    return
                }
                try Self.validate(response)
                let release = try JSONDecoder().decode(AppRelease.self, from: data)
                if let download = try release.update(after: currentVersion) {
                    available = release
                    asset = download
                    status = "Version \(release.tag_name) is available."
                } else {
                    status = "You’re up to date (\(currentVersion))."
                }
            } catch {
                status = "Couldn’t check for updates: \(error.localizedDescription)"
            }
        }
    }

    func confirmInstall() {
        guard !busy, let release = available, let asset else { return }
        let alert = NSAlert()
        alert.messageText = "Install Inbox Counts \(release.tag_name)?"
        alert.informativeText = "The app will download the release from GitHub, replace this copy, and relaunch. Your settings and history will be kept."
        alert.addButton(withTitle: "Install and Relaunch")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        busy = true
        status = "Downloading update…"
        Task {
            do {
                let bundleURL = Bundle.main.bundleURL
                guard bundleURL.pathExtension == "app", !bundleURL.path.contains("/AppTranslocation/"),
                      FileManager.default.isWritableFile(atPath: bundleURL.deletingLastPathComponent().path),
                      let helper = Bundle.main.url(forResource: "InstallUpdate", withExtension: "sh") else {
                    throw CountError("Move Inbox Counts to a writable Applications folder and reopen it before updating.")
                }
                let staging = try await Task.detached(priority: .utility) {
                    try await Self.prepare(asset: asset, version: release.tag_name, beside: bundleURL)
                }.value
                do {
                    let process = Process()
                    process.executableURL = URL(fileURLWithPath: "/bin/bash")
                    process.arguments = [helper.path, String(ProcessInfo.processInfo.processIdentifier),
                                         bundleURL.path, staging.path]
                    process.standardOutput = FileHandle.nullDevice
                    process.standardError = FileHandle.nullDevice
                    try process.run()
                    status = "Relaunching…"
                    NSApp.terminate(nil)
                } catch {
                    try? FileManager.default.removeItem(at: staging)
                    throw error
                }
            } catch {
                status = "Couldn’t install update: \(error.localizedDescription)"
                busy = false
            }
        }
    }

    nonisolated private static func validate(_ response: URLResponse) throws {
        guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw CountError("GitHub returned HTTP \(code). Try again later.")
        }
    }

    nonisolated static func prepare(asset: AppRelease.Asset, version: String, beside destination: URL) async throws -> URL {
        let fm = FileManager.default
        let temporary = fm.temporaryDirectory.appendingPathComponent("InboxCounts-\(UUID().uuidString)")
        try fm.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temporary) }
        var request = URLRequest(url: asset.browser_download_url)
        request.timeoutInterval = 120
        let (download, response) = try await URLSession.shared.download(for: request)
        defer { try? fm.removeItem(at: download) }
        try validate(response)
        let data = try Data(contentsOf: download, options: .mappedIfSafe)
        let digest = "sha256:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest == asset.digest?.lowercased() else { throw CountError("The update’s checksum did not match. Try downloading again.") }
        try run("/usr/bin/ditto", ["-x", "-k", download.path, temporary.path])
        let app = temporary.appendingPathComponent("Inbox Counts.app")
        let info = app.appendingPathComponent("Contents/Info.plist")
        guard let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: info), format: nil) as? [String: Any],
              plist["CFBundleIdentifier"] as? String == "ch.inboxcounts.macos",
              let appVersion = plist["CFBundleShortVersionString"] as? String,
              let expected = ReleaseVersion(version), ReleaseVersion(appVersion) == expected,
              let executable = plist["CFBundleExecutable"] as? String, executable == "InboxCounts",
              fm.isExecutableFile(atPath: app.appendingPathComponent("Contents/MacOS/InboxCounts").path) else {
            throw CountError("The downloaded app is invalid or does not match the release version.")
        }
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        // Stage on the destination volume before quitting, so replacement uses renames.
        let staging = destination.deletingLastPathComponent().appendingPathComponent(".InboxCounts-update-\(UUID().uuidString)")
        do {
            try fm.createDirectory(at: staging, withIntermediateDirectories: false)
            try run("/usr/bin/ditto", [app.path, staging.appendingPathComponent("Inbox Counts.app").path])
            return staging
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
    }

    nonisolated private static func run(_ executable: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CountError("Couldn’t unpack or validate the update. View the release to install it manually.") }
    }
}
