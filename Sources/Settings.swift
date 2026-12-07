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
    var onRefreshIntervalChange: (() -> Void)?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.object(forKey: "refreshInterval") as? Int ?? 300
        refreshInterval = Self.intervals.contains(saved) ? saved : 300
    }
}

