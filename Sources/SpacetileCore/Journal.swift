import CoreGraphics
import Foundation

/// One line of the diagnostic journal: what Spacetile saw and did, for `spacetile doctor` and
/// support reports. It holds bundle IDs, window numbers, Desktop numbers and frames, and never a
/// window title or document path.
public struct JournalEntry: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// Spacetile started.
        case start
        /// Every laid-out window, at launch, every 30 minutes and on a `wrong` mark.
        case snapshot
        /// The user said something looks wrong.
        case mark
        /// A window was laid out, sent, handed to a tab or stopped being laid out.
        case change
        /// A laid-out window sat somewhere other than Spacetile put it for 3 seconds or more.
        case disagreement
        /// Spacetile stopped retiling a window whose app kept moving it back.
        case stopped
        /// An app held Secure Input while a shortcut's modifier was down.
        case secureInput
    }

    /// A window as the journal records it.
    public struct Window: Codable, Equatable, Sendable {
        public var id: WindowID
        public var app: String
        public var desktop: Int?
        public var frame: [Int]?
        public var floating: Bool?

        public init(id: WindowID, app: String, desktop: Int?, frame: CGRect?, floating: Bool? = nil) {
            self.id = id
            self.app = app
            self.desktop = desktop
            self.frame = frame.map(Self.numbers)
            self.floating = floating
        }

        static func numbers(_ rect: CGRect) -> [Int] {
            [Int(rect.minX.rounded()), Int(rect.minY.rounded()), Int(rect.width.rounded()), Int(rect.height.rounded())]
        }
    }

    public var at: Date
    public var kind: Kind
    /// What happened, in a few words. Never a title.
    public var detail: String?
    public var window: Window?
    /// Where Spacetile put the window, for a disagreement.
    public var expected: [Int]?
    public var windows: [Window]?

    public init(at: Date, kind: Kind, detail: String? = nil, window: Window? = nil, expected: CGRect? = nil, windows: [Window]? = nil) {
        self.at = at
        self.kind = kind
        self.detail = detail
        self.window = window
        self.expected = expected.map(Window.numbers)
        self.windows = windows
    }

    public static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()

    public static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    /// One JSON line, without the newline.
    public var line: String { (try? Self.encoder.encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }

    /// The entries in JSON Lines text, skipping any line that doesn't parse.
    public static func parse(_ text: String) -> [JournalEntry] {
        text.split(separator: "\n").compactMap { try? decoder.decode(JournalEntry.self, from: Data($0.utf8)) }
    }
}

/// The journal's size limit: it rotates to one older file past `maxBytes`, so it never takes more
/// than twice that.
public enum JournalRotation {
    public static let maxBytes = 2 * 1024 * 1024

    public static func shouldRotate(size: Int, adding line: Int) -> Bool { size + line > maxBytes }
}

/// Spacetile's live state for `spacetile debug`, written beside the journal.
public struct DebugState: Codable, Equatable, Sendable {
    public struct Desktop: Codable, Equatable, Sendable {
        public var desktop: Int
        public var mode: String
        public var windows: [JournalEntry.Window]

        public init(desktop: Int, mode: String, windows: [JournalEntry.Window]) {
            self.desktop = desktop
            self.mode = mode
            self.windows = windows
        }
    }

    public var at: Date
    public var paused: Bool
    public var desktops: [Desktop]
    /// Windows whose app kept moving them back, which Spacetile no longer retiles this session.
    public var notRetiled: [JournalEntry.Window]
    /// Windows `TabHandover` is waiting on.
    public var waitingForTabs: [WindowID]
    /// The app holding Secure Input, if any.
    public var secureInput: String?

    public init(at: Date, paused: Bool, desktops: [Desktop], notRetiled: [JournalEntry.Window], waitingForTabs: [WindowID], secureInput: String?) {
        self.at = at
        self.paused = paused
        self.desktops = desktops
        self.notRetiled = notRetiled
        self.waitingForTabs = waitingForTabs
        self.secureInput = secureInput
    }
}

/// Reads the journal back as a summary someone can act on.
public enum Doctor {
    /// A plain-text report of the entries since `since` (all of them when nil).
    public static func report(_ entries: [JournalEntry], since: Date?, now: Date) -> String {
        let recent = entries.filter { since == nil || $0.at >= since! }.sorted { $0.at < $1.at }
        let span = since.map { "the last \(Int((now.timeIntervalSince($0) / 3600).rounded())) hours" } ?? "the whole journal"
        var lines = ["Spacetile doctor: \(span), \(recent.count) entries"]
        guard let first = recent.first else { return (lines + ["Nothing recorded."]).joined(separator: "\n") }
        lines.append("From \(stamp(first.at)) to \(stamp(recent.last!.at))")
        let starts = recent.filter { $0.kind == .start }.count
        lines.append("Starts: \(starts)")

        let marks = recent.filter { $0.kind == .mark }
        lines.append("\nMarked as wrong: \(marks.count)")
        for mark in marks { lines.append("  \(stamp(mark.at))\(mark.detail.map { " \($0)" } ?? "")") }

        let disagreements = recent.filter { $0.kind == .disagreement }
        lines.append("\nDisagreements (a window somewhere other than Spacetile put it for 3 s or more): \(disagreements.count)")
        let byKind = Dictionary(grouping: disagreements) { $0.detail ?? "other" }
        for (kind, group) in byKind.sorted(by: { $0.value.count > $1.value.count }) {
            lines.append("  \(kind): \(group.count)")
        }
        let byApp = Dictionary(grouping: disagreements.compactMap(\.window)) { $0.app }
        if !byApp.isEmpty {
            lines.append("  By app:")
            for (app, group) in byApp.sorted(by: { ($0.value.count, $1.key) > ($1.value.count, $0.key) }) {
                lines.append("    \(app): \(group.count)")
            }
        }

        let stopped = recent.filter { $0.kind == .stopped }.compactMap(\.window)
        lines.append("\nWindows no longer retiled because their app kept moving them: \(stopped.count)")
        for window in stopped { lines.append("  \(window.app) window \(window.id)") }

        let secure = recent.filter { $0.kind == .secureInput }
        lines.append("\nShortcuts held up by Secure Input: \(secure.count)")
        let holders = Dictionary(grouping: secure) { $0.detail ?? "unknown app" }
        for (holder, group) in holders.sorted(by: { $0.value.count > $1.value.count }) { lines.append("  \(holder): \(group.count)") }

        let changes = recent.filter { $0.kind == .change }
        lines.append("\nArrangement changes: \(changes.count)")
        for change in changes.suffix(20) {
            let window = change.window.map { " \($0.app) \($0.id)\($0.desktop.map { " desktop \($0)" } ?? "")" } ?? ""
            lines.append("  \(stamp(change.at)) \(change.detail ?? "")\(window)")
        }
        if let snapshot = recent.last(where: { $0.kind == .snapshot }), let windows = snapshot.windows {
            lines.append("\nLast snapshot, \(stamp(snapshot.at)): \(windows.count) windows")
            for window in windows.sorted(by: { ($0.desktop ?? 0, $0.id) < ($1.desktop ?? 0, $1.id) }) {
                let frame = window.frame.map { $0.map(String.init).joined(separator: " ") } ?? "?"
                lines.append("  desktop \(window.desktop.map(String.init) ?? "?") \(window.app) \(window.id) \(frame)\(window.floating == true ? " floating" : "")")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func stamp(_ date: Date) -> String {
        date.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false).timeSeparator(.colon))
    }
}

/// Tracks how long each laid-out window has sat away from where Spacetile put it, and reports one
/// that has for `threshold` seconds, once until it's back.
public struct DisagreementWatch: Sendable {
    public static let threshold: TimeInterval = 3
    private var since: [WindowID: Date] = [:]
    private var reported: Set<WindowID> = []

    public init() {}

    /// What's wrong with a window, or nil if it's where it should be. Only position and Desktop
    /// count: a window bigger than its tile has a minimum size, which stacking already handles.
    public static func problem(expected: CGRect, actual: CGRect?, expectedDesktop: Int?, actualDesktop: Int?, tolerance: CGFloat = 6) -> String? {
        guard let actual else { return "off screen" }
        if let expectedDesktop, let actualDesktop, expectedDesktop != actualDesktop { return "on another Desktop" }
        if abs(actual.minX - expected.minX) > tolerance || abs(actual.minY - expected.minY) > tolerance { return "moved" }
        return nil
    }

    /// Feeds one look at every window; returns the windows to report now, with their problem.
    public mutating func observe(_ problems: [WindowID: String?], now: Date) -> [(WindowID, String)] {
        var due: [(WindowID, String)] = []
        for (id, problem) in problems {
            guard let problem else {
                since[id] = nil
                reported.remove(id)
                continue
            }
            let start = since[id] ?? now
            since[id] = start
            if now.timeIntervalSince(start) >= Self.threshold, reported.insert(id).inserted { due.append((id, problem)) }
        }
        // Windows no longer laid out drop out
        for id in since.keys where problems[id] == nil {
            since[id] = nil
            reported.remove(id)
        }
        return due.sorted { $0.0 < $1.0 }
    }
}
