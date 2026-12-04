import CoreGraphics
import Foundation
import Testing
@testable import SpacetileCore

private let start = Date(timeIntervalSinceReferenceDate: 0)
private let tile = CGRect(x: 0, y: 0, width: 600, height: 800)
private let other = CGRect(x: 600, y: 0, width: 600, height: 800)

private func window(_ id: WindowID, app: Int32 = 1, _ frame: CGRect? = tile) -> TabHandover.Window {
    .init(id: id, app: app, frame: frame)
}

@Suite struct TabHandovers {
    @Test func switchingTabsHandsOverTheTile() {
        var tabs = TabHandover()
        #expect(tabs.selected(window(2), laidOut: false, away: [window(1)]) == [.replace(old: 1, new: 2)])
    }

    @Test func aNewTabWaitsInsteadOfSplittingItsTile() {
        var tabs = TabHandover()
        // ⌘T: the new tab opens at the frame of the tab it's about to be selected over
        #expect(tabs.opened(window(2), tiles: [window(1)], now: start).isEmpty)
        #expect(tabs.isWaiting(2))
        // A moment later it's selected and the old tab has left the Space
        #expect(tabs.selected(window(2), laidOut: false, away: [window(1)]) == [.replace(old: 1, new: 2)])
        #expect(!tabs.isWaiting(2))
        #expect(tabs.settle(now: start + 1).isEmpty)
    }

    @Test func aNewWindowElsewhereTilesAtOnce() {
        var tabs = TabHandover()
        #expect(tabs.opened(window(2, other), tiles: [window(1)], now: start) == [.add(2)])
        // Another app's tile at the same frame says nothing about this window
        #expect(tabs.opened(window(3, app: 2), tiles: [window(1)], now: start) == [.add(3)])
    }

    @Test func aNewWindowOverATileThatNoTabTakesTilesAfterTheWait() {
        var tabs = TabHandover()
        #expect(tabs.opened(window(2), tiles: [window(1)], now: start).isEmpty)
        #expect(tabs.settle(now: start + TabHandover.opening / 2).isEmpty)
        #expect(tabs.nextDeadline == start + TabHandover.opening)
        #expect(tabs.settle(now: start + TabHandover.opening) == [.add(2)])
        #expect(tabs.nextDeadline == nil)
    }

    @Test func closingATabHandsItsTileToTheNextTab() {
        var tabs = TabHandover()
        #expect(tabs.closed(window(1), hadTabs: true, now: start).isEmpty)
        // The next tab is selected; it was never laid out, and nothing else of the app is away
        #expect(tabs.selected(window(2), laidOut: false, away: []) == [.replace(old: 1, new: 2)])
        #expect(tabs.settle(now: start + 1).isEmpty)
    }

    @Test func closingAnUntabbedWindowClosesItsTileAtOnce() {
        var tabs = TabHandover()
        #expect(tabs.closed(window(1), hadTabs: false, now: start) == [.remove(1)])
    }

    @Test func aClosedTabNoTabTakesOverLosesItsTileAfterTheWait() {
        var tabs = TabHandover()
        _ = tabs.closed(window(1), hadTabs: true, now: start)
        // Focus goes to another app's window: not a successor
        #expect(tabs.selected(window(5, app: 2), laidOut: true, away: []).isEmpty)
        #expect(tabs.settle(now: start + TabHandover.closing) == [.remove(1)])
    }

    @Test func aSlowAppIsCaughtOnALaterLook() {
        var tabs = TabHandover()
        // First look: the old tab hasn't left its Space yet, so nothing is away
        #expect(tabs.selected(window(2), laidOut: false, away: []).isEmpty)
        // A later look finds it
        #expect(tabs.selected(window(2), laidOut: false, away: [window(1)]) == [.replace(old: 1, new: 2)])
    }

    @Test func twoTabGroupsOfOneAppEachKeepTheirTile() {
        var tabs = TabHandover()
        // Both groups' old tabs are away; the newly selected tab sits at the right-hand group's frame
        let decisions = tabs.selected(window(4, other), laidOut: false, away: [window(1, tile), window(3, other)])
        #expect(decisions.first == .replace(old: 3, new: 4))
    }

    @Test func mergingWindowsKeepsOneTile() {
        var tabs = TabHandover()
        // Window ▸ Merge All Windows: every other window leaves its Space
        // Window ▸ Merge All Windows: the focused window keeps its tile and every other window of the
        // app leaves its Space, so their tiles close up
        let merged = tabs.selected(window(1, tile), laidOut: true, away: [window(2, other), window(3, CGRect(x: 0, y: 400, width: 600, height: 400))])
        #expect(merged == [.remove(2), .remove(3)])
        // A selected tab with no tile of its own takes the first away window's
        let fresh = tabs.selected(window(9, tile), laidOut: false, away: [window(2, other), window(3, other.offsetBy(dx: 0, dy: 50))])
        #expect(fresh == [.replace(old: 2, new: 9), .remove(3)])
    }

    @Test func framesWithinRoundingMatch() {
        #expect(TabHandover.sameFrame(tile, tile.offsetBy(dx: 2, dy: -1)))
        #expect(!TabHandover.sameFrame(tile, tile.offsetBy(dx: 20, dy: 0)))
        #expect(!TabHandover.sameFrame(nil, tile))
    }
}
