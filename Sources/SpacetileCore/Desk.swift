import CoreGraphics
import Foundation

/// What Spacetile's layout decisions need to ask macOS, or to have it do. The app answers from
/// Accessibility, the window server and SkyLight; tests answer from a fake they script, so a
/// sequence of window events can be replayed and the layouts checked, time included.
@MainActor public protocol WindowSystem: AnyObject {
    /// Now. A fake steps it.
    var now: Date { get }
    /// The Space a window is on, or nil when it's on none: a tab switched away from, or minimised.
    func space(of window: WindowID) -> Int?
    func frame(of window: WindowID) -> CGRect?
    /// Where a Space's tiles go, and its spacing.
    func area(of space: Int) -> (bounds: CGRect, gap: CGFloat, ratio: Double)
    /// Moves a window to another Space.
    func move(_ window: WindowID, to space: Int)
}

/// Every Space's layout and the decisions that change them when windows come, go, minimise or
/// move between Spaces, apart from the AX and window-server calls `WindowSystem` stands for.
/// `WindowManager` keeps one and lays out whatever Spaces a call says changed.
@MainActor public struct Desk {
    /// Where a window that left the tiling for a while (minimised, native full screen) sat.
    public struct Saved: Equatable, Sendable {
        public var app: Int32
        public var space: Int
        public var slot: SpaceLayout.Slot

        public init(app: Int32, space: Int, slot: SpaceLayout.Slot) {
            self.app = app
            self.space = space
            self.slot = slot
        }
    }

    public var layouts: [Int: SpaceLayout] = [:]
    public var saved: [WindowID: Saved] = [:]
    /// Per Space, the tiled window new windows split beside.
    public var lastFocusedTiled: [Int: WindowID] = [:]
    public var tabs = TabHandover()
    /// A Space's layout the first time it's used.
    public var newLayout: (Int) -> SpaceLayout = { _ in SpaceLayout() }
    public var minimumSizes: MinimumSizes = [:]

    public init() {}

    public func layout(for space: Int) -> SpaceLayout { layouts[space] ?? newLayout(space) }

    /// The Space whose layout holds `window`.
    public func space(containing window: WindowID) -> Int? { layouts.first { $0.value.contains(window) }?.key }

    /// Lays out a window on `space`: back in the slot it left from when it's returning there,
    /// otherwise beside the last focused tile. True when it went back to its old slot.
    @discardableResult
    public mutating func place(_ window: WindowID, app: String?, on space: Int, floating: Bool, system: any WindowSystem) -> Bool {
        var layout = layout(for: space)
        defer { layouts[space] = layout }
        if let old = saved.removeValue(forKey: window), old.space == space, layout.reinsert(window, at: old.slot) { return true }
        let area = system.area(of: space)
        layout.add(window, app: app, beside: lastFocusedTiled[space], in: area.bounds, gap: area.gap,
                   floating: floating, ratio: area.ratio, minimumSizes: minimumSizes)
        return false
    }

    /// Takes a window out of every layout. Returns the Spaces that changed.
    @discardableResult
    public mutating func remove(_ window: WindowID) -> [Int] {
        let spaces = layouts.filter { $0.value.contains(window) }.map(\.key)
        for space in spaces {
            layouts[space]?.remove(window)
            if lastFocusedTiled[space] == window { lastFocusedTiled[space] = nil }
        }
        return spaces
    }

    /// Laid-out windows `alive` says are gone, so their tiles can close up: a quit or close macOS
    /// never reported would otherwise hold its tile for good. A closed tab holding its tile for the
    /// next tab isn't gone yet.
    public func gone(alive: (WindowID) -> Bool) -> [WindowID] {
        layouts.values.flatMap { $0.tree.windows + $0.floating }.filter { !alive($0) && !tabs.isWaiting($0) }
    }

    /// A window minimised (or gone full screen): it leaves the tiling, and its slot is kept so
    /// restoring it puts it back while a neighbour is still there.
    @discardableResult
    public mutating func minimised(_ window: WindowID, app: Int32) -> [Int] {
        if let space = space(containing: window), let slot = layouts[space]?.slot(of: window) {
            saved[window] = Saved(app: app, space: space, slot: slot)
        }
        return remove(window)
    }

    /// Moves a window's layout membership between Spaces, keeping float state.
    public mutating func relocate(_ window: WindowID, app: String?, from source: Int, to target: Int, system: any WindowSystem) {
        let wasFloating = layouts[source]?.floating.contains(window) ?? false
        layouts[source]?.remove(window)
        if lastFocusedTiled[source] == window { lastFocusedTiled[source] = nil }
        let area = system.area(of: target)
        var layout = layout(for: target)
        layout.add(window, app: app, beside: lastFocusedTiled[target], in: area.bounds, gap: area.gap,
                   floating: wasFloating, ratio: area.ratio, minimumSizes: minimumSizes)
        layouts[target] = layout
    }

    /// Sends a window to another Space: macOS moves it, and its layout membership follows.
    /// Returns the Spaces that changed.
    @discardableResult
    public mutating func send(_ window: WindowID, app: String?, to target: Int, system: any WindowSystem) -> [Int] {
        guard let source = space(containing: window) ?? system.space(of: window), source != target else { return [] }
        system.move(window, to: target)
        guard layouts[source]?.contains(window) == true else { return [] }
        relocate(window, app: app, from: source, to: target, system: system)
        return [source, target]
    }

    /// An app's laid-out windows, as `TabHandover` sees them.
    public func laidOut(app: Int32, windows: [WindowID: Int32], system: any WindowSystem) -> [TabHandover.Window] {
        layouts.values.flatMap { $0.tree.windows + Array($0.floating) }.filter { windows[$0] == app }
            .map { TabHandover.Window(id: $0, app: app, frame: system.frame(of: $0)) }
    }

    /// An app's laid-out windows that have left every Space: tabs switched away from or merged.
    /// `windows` maps tracked windows to their app; minimised and hidden windows are out of every
    /// layout already, so they never count.
    public func away(app: Int32, except window: WindowID, windows: [WindowID: Int32], system: any WindowSystem) -> [TabHandover.Window] {
        laidOut(app: app, windows: windows, system: system).filter { $0.id != window && system.space(of: $0.id) == nil }
    }

    /// Carries out the tab decisions that change layouts. Returns the Spaces that changed, and the
    /// windows to lay out as new, which the caller does with its rules.
    public mutating func perform(_ decisions: [TabHandover.Decision]) -> (changed: Set<Int>, add: [WindowID]) {
        var changed = Set<Int>()
        var add: [WindowID] = []
        for decision in decisions {
            switch decision {
            case let .replace(old, new):
                guard let space = space(containing: old) else { continue }
                for other in layouts.keys where other != space && layouts[other]?.contains(new) == true {
                    layouts[other]?.remove(new)
                    changed.insert(other)
                }
                layouts[space]?.replace(old, with: new)
                if lastFocusedTiled[space] == old { lastFocusedTiled[space] = layouts[space]?.tree.contains(new) == true ? new : nil }
                changed.insert(space)
            case .add(let id):
                add.append(id)
            case .remove(let id):
                changed.formUnion(remove(id))
            }
        }
        return (changed, add)
    }

    /// Rebuilds a Space from a profile snapshot. Windows `live` names that `tracked` says Spacetile
    /// tracks take their tiles; the rest leave an empty tile waiting for their app. Windows already
    /// on the Space that the profile doesn't mention stay, after the profile's.
    public mutating func restore(_ snapshot: SpaceSnapshot, on space: Int, live: [WindowRef: WindowID], tracked: (WindowID) -> Bool,
                                 apps: (WindowID) -> String?, tiling: TileAlgorithm, stacking: StackAlgorithm, system: any WindowSystem) {
        var restored = SpaceLayout(snapshot: snapshot) { ref in live[ref].flatMap { tracked($0) ? $0 : nil } }
        // The profile's shape stands; windows added from here on follow the algorithms
        restored.tiling = tiling
        restored.stacking = stacking
        let area = system.area(of: space)
        let existing = layouts[space]
        for id in existing?.tree.windows ?? [] where !restored.contains(id) {
            restored.add(id, app: apps(id), beside: nil, in: area.bounds, gap: area.gap, minimumSizes: minimumSizes)
        }
        for id in existing?.floating ?? [] where !restored.contains(id) {
            restored.add(id, beside: nil, in: area.bounds, gap: area.gap, floating: true)
        }
        layouts[space] = restored
    }
}
