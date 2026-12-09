import AppKit
import SwiftUI

enum HistoryRange: String, CaseIterable, Identifiable {
    case day = "24 hours", week = "7 days", month = "30 days", quarter = "90 days"
    var id: Self { self }
    var hours: Int {
        switch self {
        case .day: 24
        case .week: 168
        case .month: 720
        case .quarter: 2160
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    static let intervals = [0, 60, 120, 300, 600, 900, 1800, 3600]
    @Published var refreshInterval: Int {
        didSet {
            save(refreshInterval, key: "refreshInterval")
            onRefreshIntervalChange?()
        }
    }
    @Published var mailName: String {
        didSet { save(mailName, key: "mailName"); onAppearanceChange?() }
    }
    @Published var outlookName: String {
        didSet { save(outlookName, key: "outlookName"); onAppearanceChange?() }
    }
    @Published var mailColor: Color {
        didSet { saveColor(mailColor, key: "mailColor"); onAppearanceChange?() }
    }
    @Published var outlookColor: Color {
        didSet { saveColor(outlookColor, key: "outlookColor"); onAppearanceChange?() }
    }
    @Published var colorMenuBarNumbers: Bool {
        didSet {
            save(colorMenuBarNumbers, key: "colorMenuBarNumbers")
            onAppearanceChange?()
        }
    }
    @Published var showTotal: Bool {
        didSet { save(showTotal, key: "showTotal") }
    }
    @Published var historyRange: HistoryRange {
        didSet { save(historyRange.rawValue, key: "historyRange") }
    }
    @Published private(set) var syncFolder: URL?
    @Published private(set) var syncError: String?
    var onWorkInboxChange: (() -> Void)?
    var onAppearanceChange: (() -> Void)?
    var onRefreshIntervalChange: (() -> Void)?
    private let defaults: UserDefaults
    private var applyingSharedValue = false
    private var pending: Set<String> = []
    private static let syncKeys = [
        "refreshInterval", "mailName", "outlookName", "mailColor", "outlookColor",
        "colorMenuBarNumbers", "showTotal", "historyRange", "workInbox"
    ]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        mailName = defaults.string(forKey: "mailName") ?? ""
        outlookName = defaults.string(forKey: "outlookName") ?? ""
        mailColor = Self.loadColor(defaults, key: "mailColor", fallback: .indigo)
        outlookColor = Self.loadColor(defaults, key: "outlookColor", fallback: .teal)
        colorMenuBarNumbers = defaults.bool(forKey: "colorMenuBarNumbers")
        showTotal = defaults.bool(forKey: "showTotal")
        historyRange = HistoryRange(rawValue: defaults.string(forKey: "historyRange") ?? "") ?? .day
        syncFolder = defaults.url(forKey: "settingsSyncFolder")
        pending = Set(defaults.stringArray(forKey: "settingsSyncPending") ?? [])
        let saved = defaults.object(forKey: "refreshInterval") as? Int ?? 300
        refreshInterval = Self.intervals.contains(saved) ? saved : 300
    }

    var workInbox: [String: String]? {
        defaults.dictionary(forKey: "workInbox") as? [String: String]
    }

    func setWorkInbox(_ value: [String: String]) {
        save(value, key: "workInbox")
    }

    private static var iCloudDrive: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true
        )
    }

    var usesICloudSync: Bool {
        syncFolder?.standardizedFileURL == Self.iCloudDrive
            .appendingPathComponent("Inbox Counts Settings", isDirectory: true).standardizedFileURL
    }

    func enableICloudSync() {
        defaults.removeObject(forKey: "settingsSyncDisabled")
        startICloudSync(in: Self.iCloudDrive, reportUnavailable: true)
    }

    func syncUsingICloudByDefault(skipWorkInbox: Bool = false, drive: URL? = nil) {
        if syncFolder == nil && !defaults.bool(forKey: "settingsSyncDisabled") {
            startICloudSync(in: drive ?? Self.iCloudDrive, reportUnavailable: false)
        }
        sync(skipWorkInbox: skipWorkInbox)
    }

    private func startICloudSync(in drive: URL, reportUnavailable: Bool) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: drive.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            if reportUnavailable {
                syncError = "Turn on iCloud Drive in System Settings, then try again."
            }
            return
        }
        do {
            try enableSync(in: drive)
            syncError = nil
        } catch {
            let message = "Couldn’t open the Inbox Counts Settings folder in iCloud Drive."
            if syncError != message { syncError = message }
        }
    }

    func enableSync(in folder: URL) throws {
        let directory = folder.appendingPathComponent("Inbox Counts Settings", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if syncFolder != directory {
            pending.removeAll()
            defaults.removeObject(forKey: "settingsSyncPending")
        }
        syncFolder = directory
        defaults.set(directory, forKey: "settingsSyncFolder")
    }

    func disableSync() {
        defaults.set(true, forKey: "settingsSyncDisabled")
        syncFolder = nil
        syncError = nil
        pending.removeAll()
        defaults.removeObject(forKey: "settingsSyncFolder")
        defaults.removeObject(forKey: "settingsSyncPending")
    }

    func sync(skipWorkInbox: Bool = false) {
        guard let folder = syncFolder else { return }
        var failed = false
        for key in Self.syncKeys where !skipWorkInbox || key != "workInbox" {
            do {
                let file = folder.appendingPathComponent(key + ".plist")
                if pending.contains(key) {
                    try writeSharedValue(key, to: file)
                    pending.remove(key)
                } else {
                    do {
                        let data = try Data(contentsOf: file)
                        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
                        guard let value = (plist as? [String: Any])?["value"] else {
                            throw CountError("Invalid shared setting.")
                        }
                        try applySharedValue(value, key: key)
                    } catch let error as NSError where error.domain == NSCocoaErrorDomain
                        && error.code == NSFileReadNoSuchFileError {
                        try writeSharedValue(key, to: file)
                    }
                }
            } catch {
                failed = true
            }
        }
        defaults.set(pending.sorted(), forKey: "settingsSyncPending")
        let message = failed ? "Some settings couldn’t sync. Inbox Counts will retry automatically." : nil
        if syncError != message { syncError = message }
    }

    private func save(_ value: Any, key: String) {
        defaults.set(value, forKey: key)
        guard syncFolder != nil, !applyingSharedValue else { return }
        pending.insert(key)
        defaults.set(pending.sorted(), forKey: "settingsSyncPending")
    }

    private func writeSharedValue(_ key: String, to file: URL) throws {
        let fallback: [String: Any] = [
            "refreshInterval": 300, "mailName": "", "outlookName": "", "mailColor": [Double](),
            "outlookColor": [Double](), "colorMenuBarNumbers": false, "showTotal": false,
            "historyRange": HistoryRange.day.rawValue, "workInbox": [String: String]()
        ]
        let value = defaults.object(forKey: key) ?? fallback[key]!
        let data = try PropertyListSerialization.data(fromPropertyList: ["value": value], format: .xml, options: 0)
        try data.write(to: file, options: .atomic)
    }

    private func applySharedValue(_ value: Any, key: String) throws {
        applyingSharedValue = true
        defer { applyingSharedValue = false }
        switch (key, value) {
        case ("refreshInterval", let interval as Int) where Self.intervals.contains(interval):
            if refreshInterval != interval { refreshInterval = interval }
        case ("mailName", let name as String):
            if mailName != name { mailName = name }
        case ("outlookName", let name as String):
            if outlookName != name { outlookName = name }
        case ("mailColor", let rgb as [Double]), ("outlookColor", let rgb as [Double]):
            guard rgb.isEmpty || Self.validColor(rgb) else { throw CountError("Invalid shared color.") }
            guard defaults.array(forKey: key) as? [Double] != rgb else { return }
            let fallback: Color = key == "mailColor" ? .indigo : .teal
            let color = rgb.isEmpty ? fallback : Color(.sRGB, red: rgb[0], green: rgb[1], blue: rgb[2], opacity: 1)
            if key == "mailColor" { mailColor = color } else { outlookColor = color }
            defaults.set(rgb, forKey: key)
        case ("colorMenuBarNumbers", let enabled as Bool):
            if colorMenuBarNumbers != enabled { colorMenuBarNumbers = enabled }
        case ("showTotal", let enabled as Bool):
            if showTotal != enabled { showTotal = enabled }
        case ("historyRange", let raw as String):
            guard let range = HistoryRange(rawValue: raw) else { throw CountError("Invalid shared time range.") }
            if historyRange != range { historyRange = range }
        case ("workInbox", let configuration as [String: String]):
            let username = configuration["username"]
            let clientID = configuration["clientID"].flatMap(UUID.init(uuidString:))
            let tenant = configuration["tenant"]
            guard configuration.isEmpty
                || (configuration.count == 1 && username?.isEmpty == false)
                || (configuration.count == 2 && clientID != nil && tenant.map {
                    ["common", "organizations", "consumers"].contains($0) || UUID(uuidString: $0) != nil
                } == true) else { throw CountError("Invalid shared work inbox.") }
            if workInbox != configuration {
                setWorkInbox(configuration)
                onWorkInboxChange?()
            }
        default:
            throw CountError("Invalid shared setting.")
        }
    }

    func displayName(for source: InboxSource) -> String {
        let raw = source == .mail ? mailName : outlookName
        let name = raw.components(separatedBy: .controlCharacters).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? source.label : name
    }

    func color(for source: InboxSource) -> Color {
        source == .mail ? mailColor : outlookColor
    }

    func resetColors() {
        mailColor = .indigo
        outlookColor = .teal
    }

    /// Keep the separator and unavailable values in the system text color.
    func menuBarTitle(_ values: [String]) -> NSAttributedString {
        let title = NSMutableAttributedString()
        for (index, source) in InboxSource.allCases.enumerated() {
            if index > 0 {
                title.append(NSAttributedString(string: " · ", attributes: [.foregroundColor: NSColor.labelColor]))
            }
            let value = values[index]
            let tint = colorMenuBarNumbers && value != "–" ? NSColor(color(for: source)) : NSColor.labelColor
            title.append(NSAttributedString(string: value, attributes: [.foregroundColor: tint]))
        }
        return title
    }

    private func saveColor(_ color: Color, key: String) {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
        // Wide-gamut picker colors can extend beyond the sRGB component range.
        let components = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
            .map { min(1, max(0, Double($0))) }
        save(components, key: key)
    }

    private static func validColor(_ components: [Double]) -> Bool {
        components.count == 3 && components.allSatisfy { $0.isFinite && (0...1).contains($0) }
    }

    private static func loadColor(_ defaults: UserDefaults, key: String, fallback: Color) -> Color {
        guard let components = defaults.array(forKey: key) as? [Double], validColor(components) else { return fallback }
        return Color(.sRGB, red: components[0], green: components[1], blue: components[2], opacity: 1)
    }
}
