import AppKit
import Foundation

enum ThunderbirdInbox {
    private static let inboxFlag = 0x1000

    private struct Folder: Decodable {
        var flags: Int?
        var totalMsgs: Int?
        var pendingMsgs: Int?
    }

    @MainActor
    static func count(username: String) async throws -> Int {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "org.mozilla.thunderbird").isEmpty else {
            throw CountError("Open Thunderbird to keep the work inbox in sync.")
        }
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Thunderbird/Profiles")
        return try await Task.detached(priority: .utility) {
            try read(username: username, profiles: root)
        }.value
    }

    static func read(username: String, profiles root: URL) throws -> Int {
        let profiles = try FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        )
        let matches = profiles.flatMap { profile -> [(profile: URL, directory: URL)] in
            guard let prefs = try? String(contentsOf: profile.appendingPathComponent("prefs.js"), encoding: .utf8) else {
                return []
            }
            return serverDirectories(username: username, preferences: prefs, profile: profile)
                .map { (profile, $0) }
        }
        guard let account = matches.first else {
            throw CountError("No Thunderbird IMAP account matches that username. Check the username in Thunderbird → Account Settings → Server Settings.")
        }
        guard matches.count == 1 else {
            throw CountError("That username appears in multiple Thunderbird accounts or profiles. Inbox Counts needs a unique match.")
        }
        let cacheURL = account.profile.appendingPathComponent("folderCache.json")
        guard let data = try? Data(contentsOf: cacheURL) else {
            throw CountError("Thunderbird’s inbox cache is unavailable. Open the work inbox in Thunderbird and let it sync.")
        }
        return try count(in: data, directory: account.directory)
    }

    private static func serverDirectories(username: String, preferences: String, profile: URL) -> [URL] {
        let prefs = stringPreferences(preferences)
        let accounts = prefs["mail.accountmanager.accounts"]?.split(separator: ",") ?? []
        return accounts.compactMap { account in
            guard let server = prefs["mail.account.\(account).server"] else { return nil }
            let prefix = "mail.server.\(server)."
            guard prefs[prefix + "type"] == "imap",
                  prefs[prefix + "userName"]?.caseInsensitiveCompare(username) == .orderedSame else { return nil }

            if let relative = prefs[prefix + "directory-rel"], relative.hasPrefix("[ProfD]") {
                return profile.appendingPathComponent(String(relative.dropFirst("[ProfD]".count)))
            }
            if let absolute = prefs[prefix + "directory"], absolute.hasPrefix("/") {
                return URL(fileURLWithPath: absolute, isDirectory: true)
            }
            return nil
        }
    }

    private static func stringPreferences(_ text: String) -> [String: String] {
        let prefix = "user_pref("
        let suffix = ");"
        let decoder = JSONDecoder()
        var result: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            guard line.hasPrefix(prefix), line.hasSuffix(suffix) else { continue }
            let payload = line.dropFirst(prefix.count).dropLast(suffix.count)
            guard let values = try? decoder.decode([String].self, from: Data("[\(payload)]".utf8)),
                  values.count == 2 else { continue }
            result[values[0]] = values[1]
        }
        return result
    }

    static func count(in data: Data, directory: URL) throws -> Int {
        let cache = try JSONDecoder().decode([String: Folder].self, from: data)
        let accountPath = directory.standardizedFileURL.path
        let inboxes = cache.filter { path, folder in
            (folder.flags ?? 0) & inboxFlag != 0 &&
                URL(fileURLWithPath: path).deletingLastPathComponent().standardizedFileURL.path == accountPath
        }
        guard inboxes.count == 1, let inbox = inboxes.first?.value, let total = inbox.totalMsgs, total >= 0 else {
            throw CountError("Thunderbird has no unique inbox total for this account. Open its Inbox and let it finish syncing.")
        }
        let sum = total.addingReportingOverflow(inbox.pendingMsgs ?? 0)
        guard !sum.overflow, sum.partialValue >= 0 else {
            throw CountError("Thunderbird is still updating its inbox count. Try Refresh Now after syncing.")
        }
        return sum.partialValue
    }
}
