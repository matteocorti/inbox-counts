import AppKit
import SwiftUI

struct Reading {
    var count: Int?
    var updated: Date?
    var error: String?
}

@MainActor
final class InboxModel: ObservableObject {
    @Published private(set) var readings: [InboxSource: Reading] = [:]
    @Published private(set) var samples: [InboxSample] = []
    @Published private(set) var historyError: String?
    @Published private(set) var refreshing = false
    @Published private(set) var thunderbirdUsername: String?
    @Published private(set) var graphConfiguration: GraphConfiguration?
    @Published private(set) var deviceCode: GraphDeviceCode?
    @Published private(set) var connecting = false
    @Published private(set) var setupError: String?

    private let historyURL: URL
    private let settings: AppSettings
    private let graph = OutlookGraph()
    private var signInTask: Task<Void, Never>?
    private var historyLoaded = false
    private var outlookGeneration = 0
    var onStatusChange: (() -> Void)?

    init(settings: AppSettings) {
        self.settings = settings
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        historyURL = support.appendingPathComponent("Inbox Counts/history.json")
        if settings.workInbox == nil {
            if let data = UserDefaults.standard.data(forKey: "outlookGraph"),
               let configuration = try? JSONDecoder().decode(GraphConfiguration.self, from: data),
               let config = try? GraphConfiguration(clientID: configuration.clientID, tenant: configuration.tenant) {
                settings.setWorkInbox(["clientID": config.clientID, "tenant": config.tenant])
            } else if let username = UserDefaults.standard.string(forKey: "thunderbirdUsername") {
                settings.setWorkInbox(["username": username])
            } else {
                settings.setWorkInbox([:])
            }
        }
        loadWorkInbox()
        settings.onWorkInboxChange = { [weak self] in self?.applyWorkInbox() }
        do {
            samples = try History.load(from: historyURL)
            historyLoaded = true
        } catch {
            historyError = "Couldn’t open the saved history. New readings are available for this session."
        }
    }

    private func loadWorkInbox() {
        let workInbox = settings.workInbox ?? [:]
        if let clientID = workInbox["clientID"], let tenant = workInbox["tenant"] {
            graphConfiguration = try? GraphConfiguration(clientID: clientID, tenant: tenant)
        } else {
            graphConfiguration = nil
        }
        thunderbirdUsername = workInbox["username"]
    }

    private func applyWorkInbox() {
        outlookGeneration += 1
        loadWorkInbox()
        readings.removeValue(forKey: .outlook)
        onStatusChange?()
        refresh()
    }

    func refresh() {
        guard !refreshing else { return }
        refreshing = true
        let generation = outlookGeneration
        let config = graphConfiguration
        let username = thunderbirdUsername
        Task {
            async let mail: Void = update(.mail)
            async let outlook: Void = update(.outlook, using: config, thunderbirdUsername: username, generation: generation)
            _ = await (mail, outlook)
            refreshing = false
            if generation != outlookGeneration { refresh() }
        }
    }

    private func update(_ source: InboxSource, using config: GraphConfiguration? = nil, thunderbirdUsername: String? = nil, generation: Int? = nil) async {
        let result: Result<Int, Error>
        do {
            if let config {
                result = .success(try await graph.count(config))
            } else if let thunderbirdUsername {
                result = .success(try await ThunderbirdInbox.count(username: thunderbirdUsername))
            } else {
                result = .success(try await LocalInbox.count(source))
            }
        } catch {
            result = .failure(error)
        }
        guard generation == nil || generation == outlookGeneration else { return }
        switch result {
        case .success(let count):
            record(count, source: source)
        case .failure(let error):
            var reading = readings[source] ?? Reading()
            reading.error = error.localizedDescription
            readings[source] = reading
            onStatusChange?()
        }
    }

    private func record(_ count: Int, source: InboxSource) {
        let now = Date()
        readings[source] = Reading(count: count, updated: now)
        History.record(count, for: source, at: now, in: &samples)
        if historyLoaded {
            do {
                try History.save(samples, to: historyURL)
                historyError = nil
            } catch {
                historyError = "Couldn’t save hourly history. The chart still shows this session’s readings."
            }
        }
        onStatusChange?()
    }

    func connect(clientID: String, tenant: String) {
        guard !connecting else { return }
        let config: GraphConfiguration
        do {
            config = try GraphConfiguration(clientID: clientID, tenant: tenant)
        } catch {
            setupError = error.localizedDescription
            return
        }
        connecting = true
        setupError = nil
        signInTask = Task {
            defer {
                connecting = false
                deviceCode = nil
                signInTask = nil
            }
            do {
                let code = try await graph.start(config)
                try Task.checkCancellation()
                deviceCode = code
                let count = try await graph.connect(config, code: code)
                let previous = graphConfiguration
                outlookGeneration += 1
                graphConfiguration = config
                thunderbirdUsername = nil
                settings.setWorkInbox(["clientID": config.clientID, "tenant": config.tenant])
                record(count, source: .outlook)
                if let previous, previous != config {
                    try await graph.disconnect(previous)
                }
            } catch is CancellationError {
            } catch {
                if !Task.isCancelled { setupError = error.localizedDescription }
            }
        }
    }

    func cancelSignIn() {
        signInTask?.cancel()
    }

    func useLocalOutlook(thunderbirdUsername username: String?) {
        guard !connecting else { return }
        connecting = true
        Task {
            defer { connecting = false }
            do {
                if let username {
                    _ = try await ThunderbirdInbox.count(username: username)
                }
                if let config = graphConfiguration {
                    try await graph.disconnect(config)
                }
                setupError = nil
                outlookGeneration += 1
                graphConfiguration = nil
                thunderbirdUsername = username
                settings.setWorkInbox(username.map { ["username": $0] } ?? [:])
                readings.removeValue(forKey: .outlook)
                onStatusChange?()
                refresh()
            } catch {
                setupError = error.localizedDescription
            }
        }
    }

}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings()
    private lazy var model = InboxModel(settings: settings)
    private let updater = AppUpdater()
    private var item: NSStatusItem!
    private var popover: NSPopover!
    private var popoverController: NSHostingController<InboxPopover>!
    private var timer: Timer?
    private var settingsSyncTimer: Timer?
    private var historyWindow: NSWindow?
    private var setupWindow: NSWindow?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        item.button?.image = NSImage(systemSymbolName: "tray", accessibilityDescription: "Inbox Counts")
        item.button?.imagePosition = .imageLeading

        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = false
        popoverController = NSHostingController(rootView: InboxPopover(
            model: model,
            settings: settings,
            showHistory: { [weak self] in self?.showHistory() },
            showSetup: { [weak self] in self?.showSetup() },
            showSettings: { [weak self] in self?.showSettings() },
            checkForUpdates: { [weak self] in self?.showSettings(checkForUpdates: true) }
        ))
        // Keep SwiftUI content changes from growing or repositioning the popover.
        popoverController.sizingOptions = []
        popover.contentViewController = popoverController
        model.onStatusChange = { [weak self] in self?.updateStatus() }
        settings.onAppearanceChange = { [weak self] in self?.updateStatus() }
        updateStatus()
        settings.onRefreshIntervalChange = { [weak self] in self?.scheduleRefresh() }
        scheduleRefresh()
        syncSettings()
        model.refresh()
        let settingsSyncTimer = Timer(timeInterval: 5, target: self, selector: #selector(syncSettings), userInfo: nil, repeats: true)
        settingsSyncTimer.tolerance = 1
        RunLoop.main.add(settingsSyncTimer, forMode: .common)
        self.settingsSyncTimer = settingsSyncTimer
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
    }

    private func scheduleRefresh() {
        timer?.invalidate()
        timer = nil
        guard settings.refreshInterval > 0 else { return }
        let timer = Timer(timeInterval: TimeInterval(settings.refreshInterval), target: self, selector: #selector(refresh), userInfo: nil, repeats: true)
        timer.tolerance = min(15, TimeInterval(settings.refreshInterval) / 10)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @objc private func wake() {
        if settings.refreshInterval > 0 { model.refresh() }
    }

    @objc private func refresh() { model.refresh() }

    @objc private func syncSettings() {
        settings.syncUsingICloudByDefault(skipWorkInbox: model.connecting)
    }

    private func updateStatus() {
        let values = InboxSource.allCases.map { source in
            let reading = model.readings[source]
            let name = settings.displayName(for: source)
            guard let count = reading?.count else { return ("–", "\(name) unavailable") }
            let display = count.formatted()
            let stale = reading?.error != nil
            return (stale ? "\(display)*" : display, "\(name) \(display)\(stale ? " (last known count)" : "")")
        }
        if settings.colorMenuBarNumbers {
            item.button?.attributedTitle = settings.menuBarTitle(values.map(\.0))
        } else {
            // Restore native appearance when coloring is switched off.
            item.button?.attributedTitle = NSAttributedString(string: "")
            item.button?.title = values.map(\.0).joined(separator: " · ")
        }
        let description = values.map(\.1).joined(separator: ", ")
        item.button?.toolTip = description
        item.button?.setAccessibilityLabel(description)
    }

    @objc private func togglePopover() {
        guard let button = item.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            let screen = button.window?.screen ?? NSScreen.main
            let visibleFrame = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1024, height: 768)
            let size = PopoverLayout.contentSize(in: visibleFrame)
            popoverController.rootView.size = size
            popoverController.view.setFrameSize(size)
            popover.contentSize = size
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            // Constrain the actual window as well as the preferred anchoring edge.
            if let window = popoverController.view.window {
                window.setFrame(PopoverLayout.constrainedFrame(window.frame, within: visibleFrame), display: true)
            }
        }
    }

    private func showHistory() {
        popover.performClose(nil)
        if historyWindow == nil {
            historyWindow = makeWindow(title: "Hourly Inbox History", size: NSSize(width: 680, height: 415), root: HistoryView(model: model, settings: settings), resizable: true)
        }
        NSApp.activate(ignoringOtherApps: true)
        historyWindow?.makeKeyAndOrderFront(nil)
    }

    private func showSetup() {
        popover.performClose(nil)
        if setupWindow == nil {
            setupWindow = makeWindow(title: "Work Inbox Setup", size: NSSize(width: 480, height: 535), root: OutlookSetupView(model: model, settings: settings), resizable: false)
        }
        NSApp.activate(ignoringOtherApps: true)
        setupWindow?.makeKeyAndOrderFront(nil)
    }

    private func showSettings(checkForUpdates: Bool = false) {
        popover.performClose(nil)
        if settingsWindow == nil {
            settingsWindow = makeWindow(title: "Settings", size: NSSize(width: 460, height: 640),
                                        root: SettingsView(settings: settings, updater: updater), resizable: false)
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        if checkForUpdates { updater.check() }
    }

    private func makeWindow<Content: View>(title: String, size: NSSize, root: Content, resizable: Bool) -> NSWindow {
        let style: NSWindow.StyleMask = resizable ? [.titled, .closable, .miniaturizable, .resizable] : [.titled, .closable]
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: style, backing: .buffered, defer: false)
        window.contentViewController = NSHostingController(rootView: root)
        window.title = title
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}

@main
struct InboxCountsApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
