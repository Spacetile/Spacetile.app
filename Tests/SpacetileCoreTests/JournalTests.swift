import CoreGraphics
import Foundation
import Testing
@testable import SpacetileCore

private let start = Date(timeIntervalSince1970: 1_800_000_000)

@Suite struct Journals {
    @Test func entriesRoundTripAsJSONLines() {
        let entry = JournalEntry(at: start, kind: .disagreement, detail: "moved",
                                 window: .init(id: 7, app: "com.apple.Safari", desktop: 2, frame: CGRect(x: 10.4, y: 20, width: 300, height: 400)),
                                 expected: CGRect(x: 0, y: 0, width: 300, height: 400))
        let text = [entry.line, "not json", JournalEntry(at: start + 1, kind: .mark).line].joined(separator: "\n")
        let parsed = JournalEntry.parse(text)
        #expect(parsed.count == 2)
        #expect(parsed[0] == entry)
        #expect(parsed[0].window?.frame == [10, 20, 300, 400])
    }

    @Test func entriesHaveNoPlaceForATitle() throws {
        let entry = JournalEntry(at: start, kind: .change, detail: "tiled", window: .init(id: 1, app: "com.apple.TextEdit", desktop: 1, frame: nil))
        let keys = try #require(JSONSerialization.jsonObject(with: Data(entry.line.utf8)) as? [String: Any]).keys
        #expect(Set(keys) == ["at", "kind", "detail", "window"])
        let windowKeys = Set(try #require((JSONSerialization.jsonObject(with: Data(entry.line.utf8)) as? [String: Any])?["window"] as? [String: Any]).keys)
        #expect(windowKeys == ["id", "app", "desktop"])
    }

    @Test func rotatesPastTheLimit() {
        #expect(!JournalRotation.shouldRotate(size: 100, adding: 100))
        #expect(JournalRotation.shouldRotate(size: JournalRotation.maxBytes - 10, adding: 100))
    }

    @Test func doctorSummarisesByKindAndApp() {
        let safari = JournalEntry.Window(id: 1, app: "com.apple.Safari", desktop: 1, frame: nil)
        let slack = JournalEntry.Window(id: 2, app: "com.tinyspeck.slackmacgap", desktop: 2, frame: nil)
        let entries = [
            JournalEntry(at: start - 90000, kind: .disagreement, detail: "moved", window: safari),
            JournalEntry(at: start, kind: .start),
            JournalEntry(at: start + 10, kind: .disagreement, detail: "moved", window: slack),
            JournalEntry(at: start + 20, kind: .disagreement, detail: "moved", window: slack),
            JournalEntry(at: start + 30, kind: .disagreement, detail: "on another Desktop", window: safari),
            JournalEntry(at: start + 40, kind: .mark),
            JournalEntry(at: start + 50, kind: .stopped, window: slack),
            JournalEntry(at: start + 60, kind: .secureInput, detail: "Safari"),
        ]
        let report = Doctor.report(entries, since: start - 3600, now: start + 3600 * 23)
        #expect(report.contains("the last 24 hours, 7 entries"))
        #expect(report.contains("Disagreements (a window somewhere other than Spacetile put it for 3 s or more): 3"))
        #expect(report.contains("  moved: 2"))
        #expect(report.contains("    com.tinyspeck.slackmacgap: 2"))
        #expect(report.contains("Marked as wrong: 1"))
        #expect(report.contains("  com.tinyspeck.slackmacgap window 2"))
        #expect(report.contains("  Safari: 1"))
        #expect(Doctor.report([], since: nil, now: start).contains("Nothing recorded."))
    }

    @Test func aDisagreementIsReportedOnceAfterThreeSeconds() {
        var watch = DisagreementWatch()
        #expect(watch.observe([1: "moved", 2: nil], now: start).isEmpty)
        #expect(watch.observe([1: "moved", 2: nil], now: start + 2).isEmpty)
        #expect(watch.observe([1: "moved", 2: nil], now: start + 3).map(\.0) == [1])
        #expect(watch.observe([1: "moved", 2: nil], now: start + 10).isEmpty)
        // Back in place, then away again: a new report after another 3 s
        #expect(watch.observe([1: nil], now: start + 11).isEmpty)
        #expect(watch.observe([1: "moved"], now: start + 12).isEmpty)
        #expect(watch.observe([1: "moved"], now: start + 15).map(\.0) == [1])
    }

    @Test func problemsCountPositionAndDesktopOnly() {
        let tile = CGRect(x: 0, y: 0, width: 500, height: 500)
        #expect(DisagreementWatch.problem(expected: tile, actual: tile.offsetBy(dx: 3, dy: 0), expectedDesktop: 1, actualDesktop: 1) == nil)
        // Bigger than its tile: a minimum size, not a disagreement
        #expect(DisagreementWatch.problem(expected: tile, actual: CGRect(x: 0, y: 0, width: 700, height: 500), expectedDesktop: 1, actualDesktop: 1) == nil)
        #expect(DisagreementWatch.problem(expected: tile, actual: tile.offsetBy(dx: 40, dy: 0), expectedDesktop: 1, actualDesktop: 1) == "moved")
        #expect(DisagreementWatch.problem(expected: tile, actual: tile, expectedDesktop: 1, actualDesktop: 2) == "on another Desktop")
        #expect(DisagreementWatch.problem(expected: tile, actual: nil, expectedDesktop: 1, actualDesktop: nil) == "off screen")
    }
}
