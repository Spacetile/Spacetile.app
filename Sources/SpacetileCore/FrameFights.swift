import CoreGraphics
import Foundation

/// Some apps put their window back where they want it after Spacetile moves it, such as Electron
/// apps re-applying saved bounds. Retiling every time makes the window flicker for good, so after
/// `limit` reverts within `period` Spacetile stops retiling that window. It keeps its place in the
/// layout, so `retile` gives it its tile back.
public struct FrameFights: Sendable {
    public static let limit = 3
    public static let period: TimeInterval = 5

    private var reverts: [WindowID: [Date]] = [:]
    public private(set) var stopped: Set<WindowID> = []

    public init() {}

    /// Whether a move by something else undid Spacetile's frame: the window's origin is away from
    /// where Spacetile wrote it. A size-only difference is the window's minimum size, which the
    /// layout deals with by stacking.
    public static func isRevert(wrote: CGRect, now actual: CGRect, tolerance: CGFloat = 6) -> Bool {
        abs(actual.minX - wrote.minX) > tolerance || abs(actual.minY - wrote.minY) > tolerance
    }

    /// Notes a revert of `id`'s frame. True when this one makes it stop being retiled.
    public mutating func reverted(_ id: WindowID, now: Date) -> Bool {
        guard !stopped.contains(id) else { return false }
        let recent = (reverts[id] ?? []).filter { now.timeIntervalSince($0) < Self.period } + [now]
        reverts[id] = recent
        guard recent.count >= Self.limit else { return false }
        stopped.insert(id)
        reverts[id] = nil
        return true
    }

    public func isStopped(_ id: WindowID) -> Bool { stopped.contains(id) }

    /// The window closed, or `retile` asked to try again.
    public mutating func forget(_ id: WindowID) {
        reverts[id] = nil
        stopped.remove(id)
    }

    public mutating func forgetAll() {
        reverts = [:]
        stopped = []
    }
}
