import AppKit
import SpacetileCore

/// The diagnostic journal, `journal.jsonl` in Spacetile's support directory, readable by this user
/// alone. It rotates to `journal.1.jsonl` past `JournalRotation.maxBytes`, and never holds a window
/// title or document path. `state.json` beside it is the live state `spacetile debug` prints.
enum Diagnostics {
    static let journal = Paths.support.appending(path: "journal.jsonl")
    static let olderJournal = Paths.support.appending(path: "journal.1.jsonl")
    static let state = Paths.support.appending(path: "state.json")

    static func record(_ entry: JournalEntry) {
        let line = Data((entry.line + "\n").utf8)
        let manager = FileManager.default
        do {
            let size = (try? manager.attributesOfItem(atPath: journal.path)[.size] as? Int) ?? 0
            if JournalRotation.shouldRotate(size: size, adding: line.count) {
                try? manager.removeItem(at: olderJournal)
                try manager.moveItem(at: journal, to: olderJournal)
            }
            if !manager.fileExists(atPath: journal.path) {
                try Paths.writePrivately(line, to: journal)
                return
            }
            let handle = try FileHandle(forWritingTo: journal)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: line)
        } catch {
            log.error("journal: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Both journal files, oldest first.
    static func entries() -> [JournalEntry] {
        [olderJournal, journal].flatMap { file in
            (try? String(contentsOf: file, encoding: .utf8)).map(JournalEntry.parse) ?? []
        }
    }

    static func write(_ state: DebugState) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do { try Paths.writePrivately(encoder.encode(state), to: Self.state) } catch {
            log.error("debug state: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Each connected display's name and signature: config.json's `reserve` takes either.
    private static var displays: String {
        Spaces.desktops.displays.map { "  \($0.name): \($0.identity.signature)" }.joined(separator: "\n")
    }

    /// The text `spacetile doctor` prints and a saved report holds: the journal summary for the last
    /// `hours`, the displays, then the live state.
    static func report(hours: Double) -> String {
        let now = Date()
        let summary = Doctor.report(entries(), since: now - hours * 3600, now: now)
        let state = (try? String(contentsOf: Self.state, encoding: .utf8)) ?? "No state written yet: is Spacetile running?"
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
        return "Spacetile \(version), macOS \(ProcessInfo.processInfo.operatingSystemVersionString)\n\n\(summary)\n\nDisplays:\n\(displays)\n\nState now:\n\(state)\n"
    }

    /// Asks where to save a report covering the last 24 hours, for a support email.
    static func saveReport() {
        let panel = NSSavePanel()
        panel.title = "Save Diagnostic Report"
        panel.message = "The report lists app bundle IDs, window numbers, Desktops and window positions. It has no window titles."
        panel.nameFieldStringValue = "Spacetile report \(Date().formatted(.iso8601.year().month().day())).txt"
        panel.allowedContentTypes = [.plainText]
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try Data(report(hours: 24).utf8).write(to: url, options: .atomic) } catch {
            log.error("saving the report: \(error.localizedDescription, privacy: .public)")
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Runs `spacetile doctor [hours]` or `spacetile debug` from the command line. Both read files,
    /// so they work whether or not Spacetile is running. Returns false for other commands.
    static func runFromCommandLine(_ words: [String]) -> Bool {
        switch words.first {
        case "doctor":
            let hours = words.dropFirst().first.flatMap(Double.init) ?? 24
            print(report(hours: hours), terminator: "")
        case "debug":
            print((try? String(contentsOf: Self.state, encoding: .utf8)) ?? "No state written yet: is Spacetile running?")
        default:
            return false
        }
        return true
    }
}
