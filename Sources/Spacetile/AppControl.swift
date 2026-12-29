import ApplicationServices

/// The permission that lets Spacetile move other apps' windows, which macOS has renamed twice and,
/// since 27.3, can limit to chosen apps.
enum AppControl {
    /// What System Settings calls the permission on this Mac.
    static let name = if #available(macOS 27.3, *) {
        "System & App Protection Override"
    } else if #available(macOS 27, *) {
        "Device Control and Data Access"
    } else {
        "Accessibility"
    }

    /// Since macOS 27.3 an app is added to the list with + and then given chosen apps or all of them,
    /// where older versions list it with a switch.
    static let isAddedToList = if #available(macOS 27.3, *) { true } else { false }

    /// Whether access covers only the apps the user chose. `AXIsProcessTrusted` is true from the first
    /// one, but other apps' windows can't be tiled and session event taps hear nothing.
    static var isLimited: Bool {
        guard let target, let allApps, AXIsProcessTrusted() else { return false }
        return !AXIsProcessTrustedWithOptions([target: allApps] as CFDictionary)
    }

    // New in macOS 27.3, so looked up rather than linked
    private static let target = constant("kAXTrustedCheckOptionTargetBundleIdentifier")
    private static let allApps = constant("kAXTrustedCheckTargetAllApplications")

    private static func constant(_ name: String) -> CFString? {
        let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        return dlsym(defaultHandle, name)?.assumingMemoryBound(to: CFString.self).pointee
    }
}
