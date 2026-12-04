import CoreGraphics

/// What Accessibility says about a standard window, read once when Spacetile first sees it.
public struct WindowTraits: Equatable, Sendable {
    public var bundleID: String
    public var hasCloseButton: Bool
    public var hasFullScreenButton: Bool
    /// The zoom (green) button is there and enabled.
    public var canZoom: Bool
    /// Its size attribute can be set.
    public var resizable: Bool
    /// Its position attribute can be set.
    public var movable: Bool
    /// Chromium's popup and extension windows label their title bar with an `AXTitleUIElement`;
    /// tabbed browser, PWA and devtools windows don't.
    public var hasTitleElement: Bool

    public init(bundleID: String, hasCloseButton: Bool = true, hasFullScreenButton: Bool = true, canZoom: Bool = true,
                resizable: Bool = true, movable: Bool = true, hasTitleElement: Bool = false) {
        self.bundleID = bundleID
        self.hasCloseButton = hasCloseButton
        self.hasFullScreenButton = hasFullScreenButton
        self.canZoom = canZoom
        self.resizable = resizable
        self.movable = movable
        self.hasTitleElement = hasTitleElement
    }
}

/// How Spacetile treats a standard window by default, before the float and tile rules.
public enum WindowKind: Equatable, Sendable {
    case tile
    /// Kept on its Space at its own frame. `reason` is for the log.
    case float(reason: String)
    /// Left alone entirely: it can't be moved.
    case ignore

    /// Small utilities that suit their own window better than a tile, by bundle ID. `tileApps`
    /// overrides these.
    public static let utilities: Set<String> = [
        "com.apple.calculator", "com.apple.Stickies", "com.apple.clock", "com.apple.weather",
        "com.apple.Passwords", "com.apple.DigitalColorMeter", "com.apple.Dictionary", "com.apple.PhotoBooth",
        "com.apple.archiveutility", "com.apple.keychainaccess", "com.apple.systempreferences",
        "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop",
    ]

    /// Chromium browsers, whose popup windows are standard windows with a title label.
    public static let chromiumBrowsers: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary", "org.chromium.Chromium",
        "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi", "company.thebrowser.Browser",
        "com.operasoftware.Opera",
    ]

    /// Classifies a standard window. `tiles` says a tile rule names its app, which tiles any window
    /// that can be resized.
    public static func classify(_ traits: WindowTraits, tiles: Bool = false) -> WindowKind {
        guard traits.movable else { return .ignore }
        guard traits.resizable else { return .float(reason: "can't be resized") }
        if tiles { return .tile }
        if utilities.contains(traits.bundleID) { return .float(reason: "a utility") }
        if traits.hasTitleElement, chromiumBrowsers.contains(traits.bundleID) { return .float(reason: "a browser popup") }
        // Settings panes and splash screens: closable, but neither zoomable nor full-screen
        if traits.hasCloseButton, !traits.hasFullScreenButton, !traits.canZoom { return .float(reason: "a panel") }
        return .tile
    }
}

extension CGRect {
    /// A window of `size` centred in this rect: for a window that stays smaller than its tile, such
    /// as one with a fixed aspect ratio or a maximum size.
    public func centring(_ size: CGSize) -> CGRect {
        CGRect(x: (midX - size.width / 2).rounded(), y: (midY - size.height / 2).rounded(), width: size.width, height: size.height)
    }

    /// Whether a window read back at this frame stayed smaller than `target` on either axis.
    public func isSmaller(than target: CGRect, by tolerance: CGFloat = 2) -> Bool {
        width < target.width - tolerance || height < target.height - tolerance
    }
}
