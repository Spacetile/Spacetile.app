import CoreGraphics
import Foundation
import Testing
@testable import SpacetileCore

private let start = Date(timeIntervalSinceReferenceDate: 0)

/// Notes a revert `seconds` into the test; true when it stops retiling.
private func revert(_ fights: inout FrameFights, _ id: WindowID, at seconds: TimeInterval) -> Bool {
    fights.reverted(id, now: start + seconds)
}

@Suite struct FrameFightTests {
    @Test func threeRevertsWithinFiveSecondsStopRetiling() {
        var fights = FrameFights()
        let stops = [0.0, 1, 2, 3].map { revert(&fights, 1, at: $0) }
        // The third stops it, and it's reported once
        #expect(stops == [false, false, true, false])
        #expect(fights.isStopped(1))
    }

    @Test func revertsSpreadOutDontCount() {
        var fights = FrameFights()
        let stops = [0.0, 4, 9].map { revert(&fights, 1, at: $0) }
        #expect(stops == [false, false, false])
        #expect(!fights.isStopped(1))
    }

    @Test func windowsAreCountedApart() {
        var fights = FrameFights()
        let stops = [(1, 0.0), (2, 0), (1, 1), (2, 1), (1, 2)].map { revert(&fights, $0.0, at: $0.1) }
        #expect(stops == [false, false, false, false, true])
        #expect(fights.stopped == [1])
    }

    @Test func retileGivesTheTileBack() {
        var fights = FrameFights()
        for second in 0..<3 { _ = revert(&fights, 1, at: Double(second)) }
        fights.forgetAll()
        #expect(!fights.isStopped(1))
        // It starts counting from nothing again
        let again = revert(&fights, 1, at: 4)
        #expect(!again)
    }

    @Test func onlyAMovedOriginIsARevert() {
        let tile = CGRect(x: 0, y: 0, width: 500, height: 400)
        #expect(FrameFights.isRevert(wrote: tile, now: CGRect(x: 120, y: 80, width: 900, height: 700)))
        // Bigger at the same origin: a minimum size, not a revert
        #expect(!FrameFights.isRevert(wrote: tile, now: CGRect(x: 0, y: 0, width: 700, height: 400)))
        #expect(!FrameFights.isRevert(wrote: tile, now: tile.offsetBy(dx: 2, dy: 2)))
    }
}
