import AppKit
import Charts
import SwiftUI

private final class PopoverOptions: ObservableObject {
    @Published var showDetails = false
}

struct InboxPopover: View {
    @ObservedObject var model: InboxModel
    @ObservedObject var settings: AppSettings
    @StateObject private var options = PopoverOptions()
    let showHistory: () -> Void
    let showSetup: () -> Void
    let showSettings: () -> Void
    let checkForUpdates: () -> Void
    var size = CGSize(width: 640, height: 490)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Inbox Counts").font(.headline)
                Spacer()
                Button(model.refreshing ? "Refreshing…" : "Refresh Now", action: model.refresh)
                    .disabled(model.refreshing)
                Menu("More") {
                    Button("Open Graph in Window…", action: showHistory)
                    Divider()
                    Button("Work Inbox Setup…", action: showSetup)
                    Button("Settings…", action: showSettings)
                    Button("Check for Updates…", action: checkForUpdates)
                    Divider()
                    Button("Quit Inbox Counts") { NSApp.terminate(nil) }
                }
                .fixedSize()
                .help("Open the graph in a window, configure inboxes, or manage the app")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        HistoryView(model: model, settings: settings, minimumWidth: min(540, size.width))
                            .frame(height: 390)
                            .id("inbox-graph")
                        Divider()
                        DisclosureGroup("Inbox details", isExpanded: $options.showDetails) {
                            inboxDetails
                        }
                        .padding(16)
                        .id("inbox-details")
                    }
                }
                .onChange(of: options.showDetails) { expanded in
                    // Wait for the expanded rows to be laid out before revealing them.
                    DispatchQueue.main.async {
                        withAnimation {
                            proxy.scrollTo(expanded ? "inbox-details" : "inbox-graph",
                                           anchor: expanded ? .bottom : .top)
                        }
                    }
                }
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private var inboxDetails: some View {
        VStack(alignment: .leading, spacing: 13) {
            ForEach(InboxSource.allCases, id: \.self) { source in
                let reading = model.readings[source]
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(settings.displayName(for: source)).lineLimit(2)
                        Spacer()
                        Text(reading?.count?.formatted() ?? "–")
                            .monospacedDigit().fontWeight(.semibold).fixedSize()
                    }
                    if source == .outlook, model.thunderbirdUsername != nil {
                        Text("Synced by Thunderbird").font(.caption).foregroundStyle(.secondary)
                    }
                    if let date = reading?.updated {
                        Text("Updated \(date.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let error = reading?.error {
                        Text(error).font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }
}

struct HistoryView: View {
    @ObservedObject var model: InboxModel
    @ObservedObject var settings: AppSettings
    var minimumWidth: CGFloat = 540

    var body: some View {
        let range = settings.historyRange
        let end = History.hour(of: .now)
        let start = end.addingTimeInterval(-Double(range.hours - 1) * 3600)
        let points = History.plot(model.samples, from: start, through: end)
        let totals = settings.showTotal ? History.totals(model.samples, from: start, through: end) : []
        let colors: KeyValuePairs<String, Color> = settings.showTotal
            ? ["mail": settings.mailColor, "outlook": settings.outlookColor, "total": .primary]
            : ["mail": settings.mailColor, "outlook": settings.outlookColor]

        VStack(alignment: .leading, spacing: 18) {
            Picker("Time range", selection: $settings.historyRange) {
                ForEach(HistoryRange.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            Toggle("Show total (dotted line)", isOn: $settings.showTotal)
            if points.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "chart.xyaxis.line").font(.system(size: 27)).foregroundStyle(.secondary)
                    Text("No readings in this period").font(.headline)
                    Text("History starts with the first successful inbox count.").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Chart {
                    ForEach(points) { sample in
                        LineMark(
                            x: .value("Hour", sample.hour),
                            y: .value("Messages", sample.count),
                            series: .value("Sequence", sample.source.rawValue)
                        )
                        .foregroundStyle(by: .value("Inbox", sample.source.rawValue))
                        .accessibilityLabel(Text(settings.displayName(for: sample.source)))
                        PointMark(
                            x: .value("Hour", sample.hour),
                            y: .value("Messages", sample.count)
                        )
                        .foregroundStyle(by: .value("Inbox", sample.source.rawValue))
                        .accessibilityLabel(Text(settings.displayName(for: sample.source)))
                        .symbolSize(range == .day ? 23 : 9)
                    }
                    ForEach(totals) { point in
                        LineMark(
                            x: .value("Hour", point.hour),
                            y: .value("Messages", point.count),
                            series: .value("Sequence", "total")
                        )
                        .foregroundStyle(by: .value("Inbox", "total"))
                        .accessibilityLabel(Text("Total"))
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1, 5]))
                        PointMark(x: .value("Hour", point.hour), y: .value("Messages", point.count))
                            .foregroundStyle(by: .value("Inbox", "total"))
                            .accessibilityLabel(Text("Total"))
                            .symbolSize(range == .day ? 16 : 6)
                    }
                }
                .chartXScale(domain: start...end.addingTimeInterval(3600))
                .chartForegroundStyleScale(colors)
                .chartLegend(position: .bottom, alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        ForEach(InboxSource.allCases, id: \.self) { source in
                            legendItem(settings.displayName(for: source), color: settings.color(for: source))
                        }
                        if settings.showTotal { legendItem("Total", color: .primary) }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .chartYAxisLabel("Messages")
                .accessibilityLabel("Hourly inbox totals")
                .frame(maxHeight: .infinity)
            }
            Text(model.historyError ?? (settings.showTotal
                ? "Dots show the last successful reading in each hour. Solid lines connect available readings. The dotted line connects totals from hours with readings for both inboxes."
                : "Dots show the last successful reading in each hour. Lines connect available readings."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(minWidth: minimumWidth, minHeight: 340)
    }

    private func legendItem(_ name: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(name).lineLimit(1).truncationMode(.middle).help(name)
        }
        .accessibilityElement(children: .combine)
    }

}

private final class OutlookForm: ObservableObject {
    @Published var clientID = ""
    @Published var tenant = "common"
    @Published var thunderbirdUsername = ""
    @Published var showGraph = false
}

struct OutlookSetupView: View {
    @ObservedObject var model: InboxModel
    @ObservedObject var settings: AppSettings
    @StateObject private var form = OutlookForm()

    private var source: String {
        if model.graphConfiguration != nil { return "Microsoft Graph" }
        if model.thunderbirdUsername != nil { return "Thunderbird’s synced work inbox" }
        return "Legacy Outlook’s default inbox"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(settings.displayName(for: .outlook)).font(.title2.bold())
            Text("Current source: \(source)").foregroundStyle(.secondary)
            Divider()
            Text("Thunderbird").font(.headline)
            Text("Sign in to your work inbox in Thunderbird using IMAP and keep Thunderbird open. Enter the username from its Server Settings.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("Thunderbird IMAP username", text: $form.thunderbirdUsername)
                let username = form.thunderbirdUsername.trimmingCharacters(in: .whitespacesAndNewlines)
                Button("Use Thunderbird") { model.useLocalOutlook(thunderbirdUsername: username) }
                    .buttonStyle(.borderedProminent)
                    .disabled(username.isEmpty || model.connecting)
            }
            if model.graphConfiguration != nil || model.thunderbirdUsername != nil {
                Button("Use Legacy Outlook") { model.useLocalOutlook(thunderbirdUsername: nil) }
                    .disabled(model.connecting)
            }

            Divider()
            DisclosureGroup("Microsoft Graph", isExpanded: $form.showGraph) {
                graphForm
                    .padding(.top, 8)
            }
            if let error = model.setupError {
                Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(22)
        .frame(width: 480, height: 535)
        .onAppear {
            form.thunderbirdUsername = model.thunderbirdUsername ?? ""
            if let config = model.graphConfiguration {
                form.clientID = config.clientID
                form.tenant = config.tenant
                form.showGraph = true
            }
        }
    }

    private var graphForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let code = model.deviceCode {
                Text("Enter this code on the Microsoft sign-in page.")
                Text(code.user_code).font(.title.monospaced()).textSelection(.enabled)
                HStack {
                    Button("Open Microsoft Sign-in") { NSWorkspace.shared.open(code.verification_uri) }
                    Button("Copy Code") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(code.user_code, forType: .string)
                    }
                }
            } else {
                TextField("Application (client) ID", text: $form.clientID).disabled(model.connecting)
                TextField("Directory (tenant) ID", text: $form.tenant).disabled(model.connecting)
                Text("Use a Microsoft Entra public-client app with delegated Mail.ReadBasic permission. See Setup.txt.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if model.connecting {
                HStack {
                    ProgressView().controlSize(.small)
                    Button("Cancel", action: model.cancelSignIn)
                }
            } else {
                Button(model.graphConfiguration == nil ? "Connect Microsoft Graph" : "Reconnect Microsoft Graph") {
                    model.connect(clientID: form.clientID, tenant: form.tenant)
                }
                .disabled(form.clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var updater: AppUpdater

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Inbox refresh").font(.headline)
                Picker("Refresh automatically", selection: $settings.refreshInterval) {
                    ForEach(AppSettings.intervals, id: \.self) { seconds in
                        Text(seconds == 0 ? "Manually" : "Every \(seconds / 60) minute\(seconds == 60 ? "" : "s")")
                            .tag(seconds)
                    }
                }
                Text("Changes apply immediately. Refresh Now is always available.")
                    .font(.caption).foregroundStyle(.secondary)
                Divider()
                Text("Inbox names").font(.headline)
                HStack {
                    Text("Apple Mail").frame(width: 85, alignment: .leading)
                    TextField("Apple Mail", text: $settings.mailName)
                }
                HStack {
                    Text("Work inbox").frame(width: 85, alignment: .leading)
                    TextField("Outlook", text: $settings.outlookName)
                }
                Text("Leave a name blank to use its default. Changes apply immediately.")
                    .font(.caption).foregroundStyle(.secondary)
                Divider()
                Text("Graph colors").font(.headline)
                ColorPicker(settings.displayName(for: .mail), selection: $settings.mailColor, supportsOpacity: false)
                ColorPicker(settings.displayName(for: .outlook), selection: $settings.outlookColor, supportsOpacity: false)
                Toggle("Use graph colors for menu bar numbers", isOn: $settings.colorMenuBarNumbers)
                Button("Reset Graph Colors", action: settings.resetColors)
                Toggle("Show total as a dotted line in the graph", isOn: $settings.showTotal)
                Divider()
                Text("iCloud settings sync").font(.headline)
                Text("Sync starts automatically when iCloud Drive is available. Use the same Apple Account on each Mac. Microsoft sign-in and inbox history are stored on each Mac.")
                    .font(.caption).foregroundStyle(.secondary)
                if settings.usesICloudSync {
                    Text("Syncing with iCloud Drive").font(.caption).foregroundStyle(.secondary)
                    Button("Turn Off Sync", action: settings.disableSync)
                } else {
                    if settings.syncFolder != nil {
                        Text("Syncing with the folder you previously selected.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Turn Off Sync", action: settings.disableSync)
                    }
                    Button(settings.syncFolder == nil ? "Enable iCloud Sync" : "Switch to iCloud Sync",
                           action: settings.enableICloudSync)
                }
                if let error = settings.syncError {
                    Text(error).font(.caption).foregroundStyle(.secondary)
                }
                Divider()
                Text("App updates").font(.headline)
                Text("Installed version: \(updater.currentVersion)").foregroundStyle(.secondary)
                Text(updater.status).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Check for Updates…", action: updater.check).disabled(updater.busy)
                    if updater.available != nil {
                        Button("Install and Relaunch…", action: updater.confirmInstall)
                            .disabled(updater.busy)
                    }
                    if updater.busy { ProgressView().controlSize(.small) }
                }
                Link("View Releases", destination: AppUpdater.releasesURL)
                Spacer(minLength: 0)
            }
            .padding(22)
        }
        .frame(width: 460, height: 640)
    }
}
