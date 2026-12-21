import CoreGraphics
import Foundation
import Testing
@testable import SpacetileCore

/// A scripted macOS: which Space each window is on, its frame, and a clock the test steps.
@MainActor final class FakeWindowSystem: WindowSystem {
    var now = Date(timeIntervalSinceReferenceDate: 0)
    var spaces: [WindowID: Int] = [:]
    var frames: [WindowID: CGRect] = [:]
    /// Every move asked for, in order.
    var moves: [(WindowID, Int)] = []

    func space(of window: WindowID) -> Int? { spaces[window] }
    func frame(of window: WindowID) -> CGRect? { frames[window] }
    func area(of _: Int) -> (bounds: CGRect, gap: CGFloat, ratio: Double) { (screen, 0, 0.5) }
    func move(_ window: WindowID, to space: Int) {
        moves.append((window, space))
        spaces[window] = space
    }

    func advance(_ seconds: TimeInterval) { now += seconds }
}

/// A desk with `windows` tiled on Space 1, in order, each at the frame its tile gives it.
@MainActor private func desk(_ windows: [WindowID], system: FakeWindowSystem) -> Desk {
    var desk = Desk()
    for id in windows {
        system.spaces[id] = 1
        desk.place(id, app: "app", on: 1, floating: false, system: system)
        desk.lastFocusedTiled[1] = id
    }
    for (id, frame) in desk.layouts[1]!.frames(in: screen, gap: 0) { system.frames[id] = frame }
    return desk
}

@MainActor @Suite struct Desks {
    @Test func switchingTabsKeepsTheTile() {
        let system = FakeWindowSystem()
        var desk = desk([1, 2], system: system)
        let apps: [WindowID: Int32] = [1: 7, 2: 8, 3: 7]
        // Tab 3 is selected over tab 1: 1 leaves its Space, 3 arrives at its frame
        system.spaces[1] = nil
        system.frames[3] = system.frames[1]
        let away = desk.away(app: 7, except: 3, windows: apps, system: system)
        let decisions = desk.tabs.selected(.init(id: 3, app: 7, frame: system.frames[3]), laidOut: false, away: away)
        let (changed, added) = desk.perform(decisions)
        #expect(changed == [1])
        #expect(added.isEmpty)
        #expect(desk.layouts[1]?.tree.windows == [3, 2])
    }

    @Test func aNewTabWaitsThenTakesItsGroupsTile() {
        let system = FakeWindowSystem()
        var desk = desk([1, 2], system: system)
        let apps: [WindowID: Int32] = [1: 7, 2: 8, 3: 7]
        // ⌘T: window 3 opens at 1's frame. It waits rather than splitting a tile
        let opened = desk.tabs.opened(.init(id: 3, app: 7, frame: system.frames[1]),
                                      tiles: desk.laidOut(app: 7, windows: apps, system: system), now: system.now)
        #expect(opened.isEmpty)
        #expect(desk.layouts[1]?.tree.windows == [1, 2])
        // 0.15 s later it's selected and 1 has left the Space
        system.advance(0.15)
        system.spaces[1] = nil
        let away = desk.away(app: 7, except: 3, windows: apps, system: system)
        _ = desk.perform(desk.tabs.selected(.init(id: 3, app: 7, frame: system.frames[1]), laidOut: false, away: away))
        #expect(desk.layouts[1]?.tree.windows == [3, 2])
        // Nothing is left waiting when the deadline passes
        system.advance(1)
        #expect(desk.tabs.settle(now: system.now).isEmpty)
    }

    @Test func aWindowOpeningOverATileThatIsntATabTilesAfterTheWait() {
        let system = FakeWindowSystem()
        var desk = desk([1], system: system)
        let apps: [WindowID: Int32] = [1: 7, 3: 7]
        _ = desk.tabs.opened(.init(id: 3, app: 7, frame: system.frames[1]), tiles: desk.laidOut(app: 7, windows: apps, system: system), now: system.now)
        system.advance(TabHandover.opening)
        let (_, added) = desk.perform(desk.tabs.settle(now: system.now))
        #expect(added == [3])
    }

    @Test func closingATabHoldsItsTileForTheNextOne() {
        let system = FakeWindowSystem()
        var desk = desk([1, 2], system: system)
        _ = desk.tabs.closed(.init(id: 1, app: 7, frame: system.frames[1]), hadTabs: true, now: system.now)
        // The tile stays while the next tab comes up
        #expect(desk.layouts[1]?.tree.windows == [1, 2])
        system.advance(0.1)
        _ = desk.perform(desk.tabs.selected(.init(id: 4, app: 7, frame: system.frames[1]), laidOut: false, away: []))
        #expect(desk.layouts[1]?.tree.windows == [4, 2])
    }

    @Test func aClosedTabNoTabTakesOverClosesUpAfterTheWait() {
        let system = FakeWindowSystem()
        var desk = desk([1, 2], system: system)
        _ = desk.tabs.closed(.init(id: 1, app: 7, frame: system.frames[1]), hadTabs: true, now: system.now)
        system.advance(TabHandover.closing)
        let (changed, _) = desk.perform(desk.tabs.settle(now: system.now))
        #expect(changed == [1])
        #expect(desk.layouts[1]?.tree.windows == [2])
    }

    @Test func aWindowGoneUnreportedIsFoundButAClosedTabWaitingIsNot() {
        let system = FakeWindowSystem()
        var desk = desk([1, 2, 3], system: system)
        // 1's app quit without a notification; 2 is a closed tab holding its tile for the next
        _ = desk.tabs.closed(.init(id: 2, app: 7, frame: system.frames[2]), hadTabs: true, now: system.now)
        let gone = desk.gone { $0 == 3 }
        #expect(gone == [1])
        for id in gone { desk.remove(id) }
        #expect(desk.layouts[1]?.tree.windows == [2, 3])
    }

    @Test func restoringAMinimisedWindowPutsItBackInItsSlot() {
        let system = FakeWindowSystem()
        var desk = desk([1, 2, 3], system: system)
        let before = desk.layouts[1]!.frames(in: screen, gap: 0)
        let changed = desk.minimised(2, app: 9)
        #expect(changed == [1])
        #expect(desk.layouts[1]?.tree.windows == [1, 3])
        // Focus moved on meanwhile; the window still goes back where it was
        desk.lastFocusedTiled[1] = 1
        let backInSlot = desk.place(2, app: "app", on: 1, floating: false, system: system)
        #expect(backInSlot)
        #expect(desk.layouts[1]!.frames(in: screen, gap: 0) == before)
    }

    @Test func aMinimisedWindowRestoredOnAnotherSpaceIsNew() {
        let system = FakeWindowSystem()
        var desk = desk([1, 2], system: system)
        desk.minimised(2, app: 9)
        let backInSlot = desk.place(2, app: "app", on: 2, floating: false, system: system)
        #expect(!backInSlot)
        #expect(desk.layouts[2]?.tree.windows == [2])
    }

    @Test func sendingAWindowMovesItAndItsTile() {
        let system = FakeWindowSystem()
        var desk = desk([1, 2, 3], system: system)
        desk.layouts[1]?.toggleFloat(3, beside: 2, in: screen)
        let changed = desk.send(2, app: "app", to: 2, system: system)
        #expect(changed == [1, 2])
        #expect(system.moves.map(\.0) == [2] && system.moves.map(\.1) == [2])
        #expect(desk.layouts[1]?.tree.windows == [1])
        #expect(desk.layouts[2]?.tree.windows == [2])
        // A floating window stays floating
        desk.send(3, app: "app", to: 2, system: system)
        #expect(desk.layouts[2]?.floating == [3])
        // Sending to where it is does nothing
        let again = desk.send(2, app: "app", to: 2, system: system)
        #expect(again.isEmpty)
    }

    @Test func applyingAProfileRebuildsTheSpace() {
        let system = FakeWindowSystem()
        var desk = desk([5], system: system)
        let a = WindowRef(app: "a", index: 0), b = WindowRef(app: "b", index: 0), c = WindowRef(app: "c", index: 0)
        let snapshot = SpaceSnapshot(space: 1, mode: .bsp,
                                     tree: .split(axis: .horizontal, ratio: 0.6, first: .tile([a]),
                                                  second: .split(axis: .vertical, ratio: 0.5, first: .tile([b]), second: .tile([c]))),
                                     floating: [], others: [])
        // a and b are open and tracked; c's app isn't running yet
        let live = WindowRef.match([(a, 1), (b, 1), (c, 1)], to: [(10, "a", 3), (11, "b", 3)])
        desk.restore(snapshot, on: 1, live: live, tracked: { [10, 11].contains($0) }, apps: { _ in "app" },
                     tiling: .bsp, stacking: .fill, system: system)
        let layout = desk.layouts[1]!
        #expect(layout.tree.windows == [10, 11, 5])
        #expect(layout.tree.holes.count == 1)
        #expect(layout.frames(in: screen, gap: 0)[10]?.width == 480)
        // c's window turns up later and fills the tile kept for it
        system.spaces[12] = 1
        desk.place(12, app: "c", on: 1, floating: false, system: system)
        #expect(desk.layouts[1]!.tree.holes.isEmpty)
        #expect(desk.layouts[1]!.tree.windows.contains(12))
    }
}
