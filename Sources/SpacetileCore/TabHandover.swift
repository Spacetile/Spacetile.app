import CoreGraphics
import Foundation

/// Native window tabs are separate windows sharing one frame, and only the selected tab is on a
/// Space. To the window list, switching, opening or closing a tab looks like one window leaving and
/// another arriving, so this decides when that's a tab taking over its tile rather than a window
/// closing and another opening. A tile is the lasting thing; the window in it can change.
///
/// When the evidence isn't in yet, a window waits for a short, fixed time (`opening`, `closing`)
/// rather than being guessed at; `settle` then decides what's left. Time comes in as an argument,
/// so tests can step it.
public struct TabHandover: Sendable {
    /// What a decision does to the layouts.
    public enum Decision: Equatable, Sendable {
        /// `new` takes `old`'s tile, and `old` is gone.
        case replace(old: WindowID, new: WindowID)
        /// `new` is a window of its own: lay it out as usual.
        case add(WindowID)
        /// `old` closed: its tile goes.
        case remove(WindowID)
    }

    /// A laid-out window as the caller sees it now.
    public struct Window: Equatable, Sendable {
        public var id: WindowID
        /// The owning process.
        public var app: Int32
        public var frame: CGRect?

        public init(id: WindowID, app: Int32, frame: CGRect?) {
            self.id = id
            self.app = app
            self.frame = frame
        }
    }

    private enum Hold: Equatable, Sendable {
        /// A new window at the frame of one of its app's tiles: maybe a new tab.
        case opened(Window, until: Date)
        /// A tabbed window that closed: the tab selected after it takes its tile.
        case closed(Window, until: Date)

        var window: Window {
            switch self {
            case .opened(let window, _), .closed(let window, _): window
            }
        }

        var until: Date {
            switch self {
            case .opened(_, let until), .closed(_, let until): until
            }
        }
    }

    /// How long a new window at a tile's frame waits to be selected over that tile's window.
    public static let opening: TimeInterval = 0.4
    /// How long a closed tab's tile waits for the tab selected after it.
    public static let closing: TimeInterval = 0.5
    /// After a focus change, when to look for the tab it switched away from. Slow apps take longer
    /// than the first look to take the old tab off its Space.
    public static let looks: [TimeInterval] = [0.15, 0.4, 0.8]
    /// Tabs of one group share a frame, give or take rounding.
    public static let tolerance: CGFloat = 4

    private var holds: [Hold] = []

    public init() {}

    /// Windows waiting for evidence, for the debug output.
    public var waiting: [WindowID] { holds.map(\.window.id) }

    /// The earliest time `settle` has something to decide.
    public var nextDeadline: Date? { holds.map(\.until).min() }

    public static func sameFrame(_ a: CGRect?, _ b: CGRect?) -> Bool {
        guard let a, let b else { return false }
        return abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance
            && abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
    }

    /// A window opened. `tiles` are its app's laid-out windows: one at the same frame could be the
    /// tab this one is about to be selected over, so it waits.
    public mutating func opened(_ window: Window, tiles: [Window], now: Date) -> [Decision] {
        guard tiles.contains(where: { $0.app == window.app && $0.id != window.id && Self.sameFrame($0.frame, window.frame) }) else {
            return [.add(window.id)]
        }
        holds.append(.opened(window, until: now + Self.opening))
        return []
    }

    /// A laid-out window closed. One that had other tabs keeps its tile for the tab selected next.
    public mutating func closed(_ window: Window, hadTabs: Bool, now: Date) -> [Decision] {
        holds.removeAll { $0.window.id == window.id }
        guard hadTabs else { return [.remove(window.id)] }
        holds.append(.closed(window, until: now + Self.closing))
        return []
    }

    /// `window` became its app's selected window. `away` are the app's laid-out windows that have
    /// left every Space without being minimised or hidden: tabs switched away from or merged into a
    /// group. `laidOut` says whether `window` has a tile of its own already.
    ///
    /// The window takes the tile of the closed tab or away window at its frame. Failing that, a
    /// window with no tile takes the first; one with a tile keeps it. The rest of `away` close up, as
    /// merging windows into one does.
    public mutating func selected(_ window: Window, laidOut: Bool, away: [Window]) -> [Decision] {
        let closed = holds.compactMap { hold -> Window? in
            if case .closed(let old, _) = hold, old.app == window.app { return old }
            return nil
        }
        let candidates = (closed + away).filter { $0.id != window.id }
        let predecessor = candidates.first { Self.sameFrame($0.frame, window.frame) } ?? (laidOut ? nil : candidates.first)
        var decisions: [Decision] = []
        if let predecessor {
            holds.removeAll { $0.window.id == window.id || $0.window.id == predecessor.id }
            decisions.append(.replace(old: predecessor.id, new: window.id))
        }
        for other in away where other.id != predecessor?.id && other.id != window.id {
            decisions.append(.remove(other.id))
        }
        return decisions
    }

    /// Decides every hold past its deadline: a new window that no tab took over from is added, and
    /// a closed tab no other tab took over from loses its tile.
    public mutating func settle(now: Date) -> [Decision] {
        let due = holds.filter { $0.until <= now }
        holds.removeAll { $0.until <= now }
        return due.map { hold in
            switch hold {
            case .opened(let window, _): .add(window.id)
            case .closed(let window, _): .remove(window.id)
            }
        }
    }

    /// Whether `id` is waiting: a new window not yet laid out, or a closed tab still holding its tile.
    public func isWaiting(_ id: WindowID) -> Bool { holds.contains { $0.window.id == id } }
}
