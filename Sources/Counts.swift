import AppKit
import Foundation

enum InboxSource: String, CaseIterable, Codable {
    case mail, outlook

    var label: String { self == .mail ? "Apple Mail" : "Outlook" }
    var bundleID: String { self == .mail ? "com.apple.mail" : "com.microsoft.Outlook" }
    var script: String { self == .mail ? "Mail" : "Outlook" }
}

struct CountError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum LocalInbox {
    @MainActor
    static func count(_ source: InboxSource) async throws -> Int {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: source.bundleID).isEmpty else {
            throw CountError("Open \(source.label) to read its inbox.")
        }
        guard let script = Bundle.main.url(forResource: source.script, withExtension: "scpt") else {
            throw CountError("The inbox script is missing.")
        }
        return try await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = [script.path]
            let output = Pipe()
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                throw CountError("Couldn’t communicate with \(source.label).")
            }
            return try parse(String(decoding: data, as: UTF8.self), source: source)
        }.value
    }

    static func parse(_ response: String, source: InboxSource) throws -> Int {
        let value = response.trimmingCharacters(in: .whitespacesAndNewlines)
        if let count = Int(value), count >= 0 { return count }
        switch value {
        case "error:-1743":
            throw CountError("Allow Inbox Counts to control \(source.label) in System Settings → Privacy & Security → Automation.")
        case "error:-1712":
            throw CountError("\(source.label) timed out. Try Refresh Now after it finishes syncing.")
        case "no-inbox":
            throw CountError("Outlook’s default account didn’t expose an inbox. For New Outlook, select Thunderbird or Microsoft Graph in Work Inbox Setup.")
        default:
            if source == .outlook {
                throw CountError("Outlook didn’t provide a count. For New Outlook, select Thunderbird or Microsoft Graph in Work Inbox Setup.")
            }
            throw CountError("Apple Mail couldn’t return the All Inboxes count.")
        }
    }
}

struct InboxSample: Codable, Identifiable {
    let source: InboxSource
    let hour: Date
    let count: Int
    var id: String { "\(source.rawValue)-\(hour.timeIntervalSince1970)" }
}

enum History {
    static func hour(of date: Date) -> Date {
        Date(timeIntervalSince1970: floor(date.timeIntervalSince1970 / 3600) * 3600)
    }

    static func record(_ count: Int, for source: InboxSource, at date: Date, in samples: inout [InboxSample]) {
        let bucket = hour(of: date)
        samples.removeAll { $0.hour < bucket.addingTimeInterval(-90 * 24 * 3600) || ($0.hour == bucket && $0.source == source) }
        samples.append(InboxSample(source: source, hour: bucket, count: count))
    }

    static func load(from url: URL) throws -> [InboxSample] {
        do {
            return try JSONDecoder().decode([InboxSample].self, from: Data(contentsOf: url))
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
            return []
        }
    }

    static func save(_ samples: [InboxSample], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(samples).write(to: url, options: .atomic)
    }

    struct PlotPoint: Identifiable {
        let sample: InboxSample
        let segment: String
        var id: String { sample.id }
    }

    struct TotalPoint: Identifiable {
        let hour: Date
        let count: Int
        let segment: Date
        var id: Date { hour }
    }

    /// Only sum complete hourly pairs, leaving gaps when either inbox is missing.
    static func totals(_ samples: [InboxSample], from start: Date, through end: Date) -> [TotalPoint] {
        let hours = Dictionary(grouping: samples.filter { (start...end).contains($0.hour) }, by: \.hour)
        var segmentStart = start
        var previous: Date?
        return hours.keys.sorted().compactMap { hour in
            let readings = hours[hour]!
            guard readings.count == InboxSource.allCases.count,
                  Set(readings.map(\.source)).count == InboxSource.allCases.count,
                  readings.allSatisfy({ $0.count >= 0 }) else { return nil }
            var total = 0
            for reading in readings {
                let sum = total.addingReportingOverflow(reading.count)
                guard !sum.overflow else { return nil }
                total = sum.partialValue
            }
            if previous != hour.addingTimeInterval(-3600) { segmentStart = hour }
            previous = hour
            return TotalPoint(hour: hour, count: total, segment: segmentStart)
        }
    }

    static func plot(_ samples: [InboxSample], from start: Date, through end: Date) -> [PlotPoint] {
        InboxSource.allCases.flatMap { source in
            let relevant = samples.filter { $0.source == source && (start...end).contains($0.hour) }
                .sorted { $0.hour < $1.hour }
            var segmentStart = start
            var previous: Date?
            return relevant.map { sample in
                if previous != sample.hour.addingTimeInterval(-3600) { segmentStart = sample.hour }
                previous = sample.hour
                return PlotPoint(sample: sample, segment: "\(source.rawValue)-\(segmentStart.timeIntervalSince1970)")
            }
        }
    }
}
