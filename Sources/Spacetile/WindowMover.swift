import AppKit
import SpacetileCore
import CSkyLight

/// Moves windows between Spaces from macOS 27.3 on, where the window server takes a move of another
/// app's window from the Dock alone. `SpaceMovePlan` picks between the two ways left: assigning the
/// app to a Space, which is instant, and having the Dock carry one window through a Space switch, as
/// it does a window held by its title bar, which slides. The carry is from mimi (MIT).
///
/// Requests made together run as one batch. Space switches asked for meanwhile wait for it.
enum WindowMover {
    static let isNeeded = if #available(macOS 27.3, *) { true } else { false }

    /// Every app window on a Desktop, with the window server's Space IDs.
    static var windows: () -> [SpaceMovePlan.Window] = { [] }
    /// Sets a window's frame, and lays a Desktop out again after a window was given another frame to get there.
    static var place: (WindowID, CGRect) -> Void = { _, _ in }
    static var layOut: (Spaces.ID) -> Void = { _ in }
    /// Called before the display goes back to the Space a carry started from, and once it's there.
    static var returning: (Spaces.ID) -> Void = { _ in }
    static var returned: (Spaces.ID) -> Void = { _ in }
    /// Called once every window asked for has moved or been given up on.
    static var finished: () -> Void = {}
    /// Called with the windows macOS left where they were.
    static var stranded: ([WindowID]) -> Void = { _ in }

    /// Where each window asked for goes, until its batch is done.
    private static var targets: [WindowID: Spaces.ID] = [:]
    private static var running = false

    static func isMoving(_ window: WindowID) -> Bool { targets[window] != nil }

    static func move(_ window: WindowID, to target: Spaces.ID) {
        targets[window] = target
        Spaces.moving = true
        guard !running else { return }
        running = true
        Task { await run() }
    }

    /// Lets go of a window the Dock still holds for a Spacetile that quit mid-carry: until then the
    /// Dock ignores every swipe between Spaces.
    static func releaseHeldWindow() {
        if isNeeded { drag?(dragEnd, 0) }
    }

    private static func run() async {
        // A switch under way would carry the window from the wrong Space
        while Spaces.switching { await pause(0.02) }
        let shown = Spaces.desktops.displays.map(\.current)
        var left: [WindowID] = []
        while !targets.isEmpty {
            let batch = targets
            for step in SpaceMovePlan.steps(moving: batch, windows: allWindows(including: batch.keys)) {
                switch step {
                case let .assign(app, windows, target): await assign(app, windows, to: target)
                case let .carry(window, from, target): await carry(window, from: from, to: target)
                }
            }
            left += batch.filter { Spaces.realSpace(of: $0.key) != $0.value }.map(\.key)
            // One asked for again meanwhile goes round once more
            for (window, target) in batch where targets[window] == target { targets[window] = nil }
        }
        finished()
        if !left.isEmpty { stranded(left) }
        await goBack(to: shown)
        running = false
        Spaces.moving = false
        Spaces.switchWaiting()
    }

    /// `windows`, with the ones being moved that it leaves out, such as small panels and background apps' windows.
    private static func allWindows(including moving: some Sequence<WindowID>) -> [SpaceMovePlan.Window] {
        let listed = windows()
        let missing = Set(moving).subtracting(listed.map(\.id))
        guard !missing.isEmpty else { return listed }
        let info = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        return listed + info.compactMap { entry in
            guard let id = entry[kCGWindowNumber as String] as? WindowID, missing.contains(id),
                  let app = entry[kCGWindowOwnerPID as String] as? pid_t, let space = Spaces.realSpace(of: id) else { return nil }
            return .init(id: id, app: app, space: space)
        }
    }

    /// Puts back the Spaces that were showing, unless a switch is waiting to go somewhere else.
    private static func goBack(to shown: [Spaces.ID]) async {
        let away = shown.filter { !Spaces.isShowing($0) }
        guard !away.isEmpty else { return }
        // The Dock ignores a swipe too soon after letting go of a window
        await pause(Spaces.settle)
        guard !Spaces.isSwitchWaiting else { return }
        for space in away {
            returning(space)
            await show(space)
            returned(space)
        }
    }

    // MARK: - The two ways

    /// Assigns an app to a Space, as Options → Assign To in the Dock does, which moves its windows there
    /// at once, then drops the assignment so new windows open where they normally would.
    private static func assign(_ app: pid_t, _ windows: [WindowID], to target: Spaces.ID) async {
        let connection = SLSMainConnectionID()
        SLSProcessAssignToSpace(connection, app, UInt64(target))
        let moved = await wait(0.3) { windows.allSatisfy { Spaces.realSpace(of: $0) == target } }
        SLSProcessAssignToSpace(connection, app, 0)
        log.notice("assigned pid \(app) to space \(target), \(windows.count) window(s): \(moved ? "moved" : "not all moved", privacy: .public)")
    }

    private static let dragStart: Int32 = 1, dragEnd: Int32 = 2
    private static let drag: (@convention(c) (Int32, UInt32) -> Void)? = {
        let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        return dlsym(defaultHandle, "CoreDockSendDragWindowMessage").map { unsafeBitCast($0, to: (@convention(c) (Int32, UInt32) -> Void).self) }
    }()

    /// Shows the window's Space, puts it on `target`'s display if it's on another, has the Dock hold the window, and switches to `target` with the
    /// keyboard shortcut's own key press: the Dock ignores swipes while it holds a window.
    private static func carry(_ window: WindowID, from: Spaces.ID, to target: Spaces.ID) async {
        var desktops = Spaces.desktops
        guard let drag, let start = desktops.id(real: from), let end = desktops.id(real: target),
              let display = desktops.display(of: end) else {
            return log.error("carry \(window): no way from space \(from) to \(target)")
        }
        if !Spaces.isShowing(start) {
            await show(start)
            await pause(Spaces.settle)
            desktops = Spaces.desktops
        }
        if !display.spaces.contains(start) {
            // The Dock carries within one display. Setting the frame crosses to the Space showing on the other
            place(window, display.frame.insetBy(dx: display.frame.width / 4, dy: display.frame.height / 4))
            guard await wait(1, until: { Spaces.realSpace(of: window).flatMap(desktops.id(real:)).map(display.spaces.contains) ?? false }) else {
                return log.error("carry \(window): didn't cross to the display with space \(target)")
            }
        }
        defer { if !display.spaces.contains(start) { layOut(end) } }
        guard Spaces.realSpace(of: window) != target, let steps = desktops.display(of: end)?.steps(to: end), steps != 0 else { return }
        // Switch to Desktop N goes there in one slide, but which Desktop N is across displays is
        // unclear, so with several displays the arrows step there on the display under the pointer
        let number = desktops.displays.count == 1 || desktops.spansDisplays ? display.spaces.firstIndex(of: end).flatMap { $0 < 16 ? $0 : nil } : nil
        let hotKey = CGSSymbolicHotKey(number.map { 118 + $0 } ?? (steps > 0 ? 81 : 79))
        if number == nil { Spaces.movePointer(onto: display) }
        let enabled = CGSIsSymbolicHotKeyEnabled(hotKey)
        if !enabled { CGSSetSymbolicHotKeyEnabled(hotKey, true) }
        drag(dragEnd, 0)
        drag(dragStart, window)
        await pause(0.05)
        for _ in 0..<(number == nil ? abs(steps) : 1) {
            let before = Spaces.desktops.display(of: end)?.current
            Spaces.postSymbolicHotKey(hotKey)
            guard await wait(1.5, until: { Spaces.desktops.display(of: end)?.current != before }) else { break }
        }
        let moved = await wait(0.3) { Spaces.realSpace(of: window) == target }
        drag(dragEnd, window)
        if !enabled { CGSSetSymbolicHotKeyEnabled(hotKey, false) }
        log.notice("carried window \(window) from space \(from) to \(target): \(moved ? "moved" : "not moved", privacy: .public)")
    }

    private static func show(_ space: Spaces.ID) async {
        await withCheckedContinuation { continuation in
            if !Spaces.swipe(to: space, guarded: false, then: { continuation.resume() }) { continuation.resume() }
        }
    }

    // MARK: - Waiting

    private static func pause(_ seconds: TimeInterval) async { try? await Task.sleep(for: .seconds(seconds)) }

    /// Whether `condition` came true within `timeout`.
    private static func wait(_ timeout: TimeInterval, until condition: () -> Bool) async -> Bool {
        let deadline = Date() + timeout
        while !condition() {
            guard Date() < deadline else { return false }
            await pause(0.005)
        }
        return true
    }
}
