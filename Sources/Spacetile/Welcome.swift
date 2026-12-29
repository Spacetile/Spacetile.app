import AppKit
import SpacetileCore
import SwiftUI

/// First-run guide: why Spacetile needs Accessibility and a button that asks for it, with the EULA
/// agreed to by going on from there, the macOS settings it relies on, whose shortcuts to start from,
/// a suggested arrangement of the windows already open, then the few shortcuts worth learning first. Shown on first launch, whenever Accessibility is missing and
/// when the EULA has changed; Settings › Permissions brings it back.
final class Welcome {
    static let seenKey = "welcomeSeen"
    private let model: WelcomeModel
    private var refresh: Timer?

    private lazy var window: NSWindow = {
        let window = NSWindow(contentViewController: NSHostingController(rootView: WelcomeView(model: model)))
        window.title = "Welcome to Spacetile"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        // Checks only change while someone is looking at them, so poll only then
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopRefreshing() }
        }
        return window
    }()

    /// Set once tiling starts, for the suggested-arrangement page.
    var manager: WindowManager? {
        get { model.manager }
        set { model.manager = newValue }
    }

    init(settings: @escaping () -> SpacetileCore.Settings, saveKeys: @escaping ([String: String]) -> Void) {
        model = WelcomeModel(settings: settings)
        model.saveKeys = saveKeys
        model.close = { [weak self] in self?.window.close() }
    }

    func show(page: WelcomeModel.Page? = nil) {
        model.refresh()
        model.page = page ?? (TilingPrerequisite.missing == nil && !model.limited ? .macOS : .permission)
        DockPresence.show(window)
        refresh?.invalidate()
        refresh = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [model] _ in
            MainActor.assumeIsolated { model.refresh() }
        }
        refresh?.tolerance = 0.3
    }

    /// Development aid for `spacetile-ctl welcome-shot <permission|macOS|presets|keys> <path>`, rendered by
    /// SwiftUI like the mini-map snapshot.
    func snapshot(page: String, to path: String) {
        model.refresh()
        model.page = ["permission": .permission, "macOS": .macOS, "presets": .presets, "suggest": .suggest, "keys": .keys][page] ?? .permission
        if model.page == .suggest { model.suggest() }
        let renderer = ImageRenderer(content: WelcomeView(model: model)
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light))
        renderer.scale = 2
        guard let tiff = renderer.nsImage?.tiffRepresentation else { return }
        try? NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    private func stopRefreshing() {
        refresh?.invalidate()
        refresh = nil
        UserDefaults.standard.set(true, forKey: Self.seenKey)
    }
}

@Observable final class WelcomeModel {
    enum Page { case permission, macOS, presets, suggest, keys }

    /// The suggested arrangement as the page shows it: each Desktop's groups and app names.
    struct Suggestion {
        struct Line: Identifiable {
            let id: Int
            let title: String
            let apps: String
            let stacked: Bool
        }

        let lines: [Line]
        let profile: Profile
    }

    var page = Page.permission
    var trusted = AXIsProcessTrusted()
    var limited = AppControl.isLimited
    var eulaAccepted = EULA.isAccepted()
    var checks: [SetupCheck] = []
    let settings: () -> SpacetileCore.Settings
    var close: () -> Void = {}
    var saveKeys: ([String: String]) -> Void = { _ in }
    /// The shortcuts chosen on the presets page; nil is Spacetile's own.
    var preset: KeyPreset?
    var manager: WindowManager?
    var suggestion: Suggestion?
    /// The suggestion was applied, so the page offers Undo.
    var appliedSuggestion = false
    /// Only a choice made on the page changes shortcuts, so passing through the guide again keeps
    /// ones the user recorded.
    var chosePreset = false

    /// Puts the chosen shortcuts in place, unless they're the ones in use already.
    func applyPreset() {
        guard chosePreset else { return }
        let keys = preset?.settingsKeys ?? SpacetileCore.Settings.default.keys
        if settings().keys != keys { saveKeys(keys) }
    }

    init(settings: @escaping () -> SpacetileCore.Settings) { self.settings = settings }

    func refresh() {
        trusted = AXIsProcessTrusted()
        limited = AppControl.isLimited
        eulaAccepted = EULA.isAccepted()
        checks = SetupCheck.all(spaceCount: Spaces.mostDesktops).filter { $0.id != SetupCheck.accessibilityID }
    }

    /// Going on from the first page agrees to the EULA; tiling waits for it.
    func acceptEULA() {
        if !eulaAccepted { EULA.accept() }
        eulaAccepted = true
    }

    /// Adds Spacetile to the permission's list with the system prompt, and opens that list.
    func requestAccess() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        openPermissionSettings()
    }

    func openPermissionSettings() {
        if let pane = URL(string: SetupCheck.accessibilityPane) { NSWorkspace.shared.open(pane) }
    }

    /// What to do in System Settings, or nil once Spacetile can control every app.
    var permissionSteps: LocalizedStringKey? {
        if limited {
            return "Shortcuts still work for those apps, but mouse gestures don't, and other apps' windows stay where they are. To tile every app, select Spacetile in the list, click **−**, then add it again with **+** and choose **Override System Protections**."
        }
        guard !trusted else { return nil }
        return AppControl.isAddedToList
            ? "Click the button, then click **+** under the list that opens and choose Spacetile. Choose **Override System Protections**, click **OK** beside each warning, then **Allow**. The warnings list everything the permission allows any app to do, not what Spacetile does with it. **Choose Apps** would tile only the apps you pick."
            : "Click the button, then turn on Spacetile in the list that opens. This window notices when you do."
    }

    func keys(for commands: [String]) -> String? { settings().shortcutText(commands) }

    /// Works out the suggestion for the windows open now.
    func suggest() {
        appliedSuggestion = false
        suggestion = manager?.suggestion().map { desktops, profile in
            Suggestion(lines: desktops.map { desktop in
                Suggestion.Line(id: desktop.number, title: desktop.groups.map(\.title).joined(separator: ", "),
                                apps: desktop.apps.map(Self.appName).joined(separator: ", "), stacked: desktop.mode == .stack)
            }, profile: profile)
        }
    }

    /// Leaves the presets page for the suggestion, or straight for the shortcuts when there's
    /// nothing to suggest (no windows open, or tiling hasn't started).
    func afterPresets() {
        suggest()
        page = suggestion == nil ? .keys : .suggest
    }

    func useSuggestion() {
        guard let suggestion, let manager else { return }
        manager.applySuggestion(suggestion.profile)
        appliedSuggestion = true
    }

    func undoSuggestion() {
        manager?.undoSuggestion()
        appliedSuggestion = false
    }

    private static func appName(_ bundleID: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            .map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? bundleID
    }
}

struct WelcomeView: View {
    var model: WelcomeModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch model.page {
            case .permission: permission
            case .macOS: macOS
            case .presets: presets
            case .suggest: suggest
            case .keys: keys
            }
        }
        .padding(24)
        .frame(width: 560, height: 460, alignment: .topLeading)
    }

    private var permission: some View {
        Group {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                Text("Welcome to Spacetile").font(.title2.weight(.semibold))
            }
            Text("Spacetile tiles your windows on macOS's own Spaces, and moves them between Spaces with the keyboard and mouse.")
            Text("To move and resize other apps' windows it needs the \(AppControl.name) permission. It reads each window's title, position and size, never what's in it unless you turn on window previews in Settings.")
                .foregroundStyle(.secondary)
            if model.limited {
                Label("Spacetile can only tile the apps you chose", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            } else {
                Label(model.trusted ? "\(AppControl.name) is on" : "Waiting for permission…",
                      systemImage: model.trusted ? "checkmark.circle.fill" : "hourglass")
                    .foregroundStyle(model.trusted ? .green : .secondary)
            }
            if let steps = model.permissionSteps {
                Text(steps).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Text(LocalizedStringKey("By continuing you agree to the [End User Licence Agreement](\(EULA.url.absoluteString))."))
                .font(.callout)
            footer {
                if model.limited {
                    Button("Open System Settings…") { model.openPermissionSettings() }
                }
                if model.trusted {
                    Button("Continue") {
                        model.acceptEULA()
                        model.page = .macOS
                    }
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("Open System Settings…") {
                        model.acceptEULA()
                        model.requestAccess()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
    }

    private var macOS: some View {
        Group {
            heading("Check your macOS settings", symbol: "gearshape.2")
            Text("A few macOS settings change how Spaces behave. Fix any marked here; you can change them later in Settings › Permissions.")
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(model.checks) { SetupCheckRow(check: $0) }
                }
            }
            footer {
                Button("Continue") { model.page = .presets }.keyboardShortcut(.defaultAction)
            }
        }
    }

    /// Spacetile's own shortcuts, or another window manager's for people moving over.
    private var presets: some View {
        Group {
            heading("Choose your shortcuts", symbol: "command")
            Text("Coming from another window manager? Start from its shortcuts. Spacetile's own fill in everything it doesn't have. You can switch any time in Settings › Keys.")
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 6) {
                    presetRow(nil, title: "Spacetile", detail: "⌥ to focus and switch Spaces, ⌥⇧ to move, ⌥⌃ to place and size.")
                    ForEach(KeyPreset.all) { presetRow($0, title: $0.name, detail: $0.note) }
                }
            }
            footer {
                Button("Continue") {
                    model.applyPreset()
                    model.afterPresets()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func presetRow(_ preset: KeyPreset?, title: String, detail: String) -> some View {
        let chosen = model.preset?.id == preset?.id
        return Button {
            model.preset = preset
            model.chosePreset = true
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: chosen ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(chosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(chosen ? AnyShapeStyle(Color.accentColor.opacity(0.12)) : AnyShapeStyle(.quinary), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    /// The windows already open, grouped by type onto Desktops: one click arranges and saves them.
    private var suggest: some View {
        Group {
            heading("Arrange the windows you have open", symbol: "rectangle.3.group")
            Text("Spacetile can put your open apps on Desktops by type and tile each Desktop, then save that as a profile to apply again. It looks only at which apps are open, never at what's in their windows.")
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(model.suggestion?.lines ?? []) { line in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("Desktop \(line.id)").font(.headline).frame(width: 84, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(line.title + (line.stacked ? " · stacked" : ""))
                                Text(line.apps).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quinary, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            if model.appliedSuggestion, let name = model.suggestion?.profile.name {
                Label("Arranged, and saved as the profile “\(name)”.", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            }
            footer {
                if model.appliedSuggestion {
                    Button("Undo") { model.undoSuggestion() }
                    Button("Continue") { model.page = .keys }.keyboardShortcut(.defaultAction)
                } else {
                    Button("Not Now") { model.page = .keys }
                    Button("Use This") { model.useSuggestion() }.keyboardShortcut(.defaultAction)
                }
            }
        }
    }

    private var keys: some View {
        Group {
            heading("Five shortcuts to start with", symbol: "keyboard")
            VStack(alignment: .leading, spacing: 10) {
                shortcut("Focus the window to the left, below, above or right", ["focus west", "focus south", "focus north", "focus east"])
                shortcut("Switch to a Space", (1...9).map { "space \($0)" })
                shortcut("Send the focused window to a Space", (1...9).map { "send \($0)" })
                shortcut("Float or tile the focused window", ["float"])
                shortcut("Pause or resume tiling", ["pause"])
            }
            Text("Every action and its keys are in Settings › Keys. Click the menu-bar item for a map of your Spaces and the rest of Spacetile's actions.")
                .font(.callout).foregroundStyle(.secondary)
            Spacer()
            footer {
                Button("Done") { model.close() }.keyboardShortcut(.defaultAction)
            }
        }
    }

    private func heading(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol).font(.title2.weight(.semibold)).labelStyle(.titleAndIcon)
    }

    private func shortcut(_ title: String, _ commands: [String]) -> some View {
        HStack {
            Text(title)
            Spacer()
            if let keys = model.keys(for: commands) {
                Keycap(text: keys, dimmed: false)
            } else {
                Text("No shortcut yet; set one in Settings › Keys").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Skip on the left, the page's next step on the right. The first page has no Skip until the
    /// EULA is agreed to, as skipping it would leave Spacetile waiting.
    private func footer<Next: View>(@ViewBuilder next: () -> Next) -> some View {
        HStack {
            if model.page != .keys, model.page != .suggest, model.page != .permission || model.eulaAccepted {
                Button("Skip") { model.close() }
                    .help(model.trusted ? "Close this guide" : "Close this guide; Spacetile starts as soon as Accessibility is on")
            }
            Spacer()
            next()
        }
    }
}
