import AppKit
import Carbon
import IOKit
import SpacetileCore

/// Notices an app holding Secure Input, which stops ⌥ shortcuts reaching Spacetile, and says which.
/// It polls every two seconds for the menu-bar panel, and listens to modifier keys alone, never
/// typed characters, so that holding a shortcut's modifier while it's on shows a notice at once.
final class SecureInputWatch {
    static let shared = SecureInputWatch()

    /// Secure Input is on, held by `app` when macOS says which.
    struct Hold: Equatable {
        let app: String?
    }

    private(set) var hold: Hold?
    var onChange: () -> Void = {}
    /// The chords registered now, so only a modifier that starts one of them counts.
    var bound: () -> [KeyChord] = { [] }

    private let notice = Overlay()
    private var monitor: Any?
    private var timer: Timer?
    private var lastNotice = Date.distantPast

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated { self.poll() }
        }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            MainActor.assumeIsolated { self?.modifiersChanged(event.modifierFlags) }
        }
        poll()
    }

    private func poll() {
        let now = IsSecureEventInputEnabled() ? Hold(app: Self.holderName()) : nil
        guard now != hold else { return }
        hold = now
        log.notice("secure input \(now.map { "held by \($0.app ?? "an unknown app")" } ?? "released", privacy: .public)")
        onChange()
    }

    private func modifiersChanged(_ flags: NSEvent.ModifierFlags) {
        let pressed = Set([(NSEvent.ModifierFlags.control, KeyChord.Modifier.ctrl), (.option, .alt), (.shift, .shift), (.command, .cmd)]
            .filter { flags.contains($0.0) }.map(\.1))
        guard IsSecureEventInputEnabled(), SecureInputNotice.blocks(pressed, bound: bound()),
              Date().timeIntervalSince(lastNotice) > 20 else { return }
        lastNotice = Date()
        poll()
        let name = hold?.app
        Diagnostics.record(JournalEntry(at: Date(), kind: .secureInput, detail: name))
        guard let frame = Spaces.desktops.active?.frame else { return }
        notice.flash(CGRect(x: frame.midX - 260, y: frame.midY - 70, width: 520, height: 140),
                     as: .refused(SecureInputNotice.message(holder: name)), for: 5)
    }

    /// The process holding Secure Input, from the console user's session in the IORegistry. macOS
    /// sometimes names loginwindow when the real holder is in the background.
    private static func holderName() -> String? {
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        guard let users = IORegistryEntryCreateCFProperty(root, "IOConsoleUsers" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? [[String: Any]] else { return nil }
        let pid = users.lazy.compactMap { $0["kCGSSessionSecureInputPID"] as? Int }.first { $0 > 0 }
        return pid.flatMap { NSRunningApplication(processIdentifier: pid_t($0))?.localizedName }
    }
}
