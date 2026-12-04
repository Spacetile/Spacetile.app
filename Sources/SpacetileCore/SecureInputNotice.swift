/// While an app holds Secure Input (a password field, some terminals and password managers),
/// macOS doesn't deliver ⌥ shortcuts to other apps. Shortcuts with ⌃ or ⌘ in them usually still
/// arrive. This decides when a modifier press is a shortcut being held up, and what to say about it.
public enum SecureInputNotice {
    /// Whether holding `pressed` starts one of `bound`'s chords that Secure Input holds up: an ⌥
    /// chord with no ⌃ or ⌘.
    public static func blocks(_ pressed: Set<KeyChord.Modifier>, bound: [KeyChord]) -> Bool {
        guard pressed.contains(.alt), pressed.isDisjoint(with: [.ctrl, .cmd]) else { return false }
        return bound.contains { $0.modifiers == pressed }
    }

    /// The notice shown over the active display. `holder` is the app's name, if macOS says.
    public static func message(holder: String?) -> String {
        let who = holder.map { "\($0) is holding Secure Input" } ?? "An app is holding Secure Input"
        return "\(who), so ⌥ shortcuts can't reach Spacetile. Shortcuts with ⌃ or ⌘ usually still work, and locking and unlocking the screen clears a stuck hold."
    }

    /// The menu-bar panel's line while it lasts.
    public static func status(holder: String?) -> String {
        "\(holder ?? "An app") is holding Secure Input: ⌥ shortcuts paused"
    }
}
