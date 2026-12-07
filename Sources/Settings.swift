import AppKit
import SwiftUI

@MainActor
final class AppSettings: ObservableObject {
    static let intervals = [0, 60, 120, 300, 600, 900, 1800, 3600]
    @Published var refreshInterval: Int {
        didSet {
            defaults.set(refreshInterval, forKey: "refreshInterval")
            onRefreshIntervalChange?()
        }
    }
    @Published var mailName: String {
        didSet { defaults.set(mailName, forKey: "mailName"); onAppearanceChange?() }
    }
    @Published var outlookName: String {
        didSet { defaults.set(outlookName, forKey: "outlookName"); onAppearanceChange?() }
    }
    @Published var mailColor: Color {
        didSet { saveColor(mailColor, key: "mailColor"); onAppearanceChange?() }
    }
    @Published var outlookColor: Color {
        didSet { saveColor(outlookColor, key: "outlookColor"); onAppearanceChange?() }
    }
    @Published var colorMenuBarNumbers: Bool {
        didSet {
            defaults.set(colorMenuBarNumbers, forKey: "colorMenuBarNumbers")
            onAppearanceChange?()
        }
    }
    @Published var showTotal: Bool {
        didSet { defaults.set(showTotal, forKey: "showTotal") }
    }
    var onAppearanceChange: (() -> Void)?
    var onRefreshIntervalChange: (() -> Void)?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        mailName = defaults.string(forKey: "mailName") ?? ""
        outlookName = defaults.string(forKey: "outlookName") ?? ""
        mailColor = Self.loadColor(defaults, key: "mailColor", fallback: .indigo)
        outlookColor = Self.loadColor(defaults, key: "outlookColor", fallback: .teal)
        colorMenuBarNumbers = defaults.bool(forKey: "colorMenuBarNumbers")
        showTotal = defaults.bool(forKey: "showTotal")
        let saved = defaults.object(forKey: "refreshInterval") as? Int ?? 300
        refreshInterval = Self.intervals.contains(saved) ? saved : 300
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
        defaults.set(components, forKey: key)
    }

    private static func loadColor(_ defaults: UserDefaults, key: String, fallback: Color) -> Color {
        guard let components = defaults.array(forKey: key) as? [Double], components.count == 3,
              components.allSatisfy({ $0.isFinite && (0...1).contains($0) }) else { return fallback }
        return Color(.sRGB, red: components[0], green: components[1], blue: components[2], opacity: 1)
    }
}
