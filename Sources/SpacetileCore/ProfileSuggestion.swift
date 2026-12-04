/// A first profile built from the windows already open, for the Welcome guide: apps grouped by
/// type, one group per Desktop. It reads only bundle IDs, app categories and window counts, never
/// titles.
public enum ProfileSuggestion {
    /// The kinds of app that share a Desktop, in the order they take Desktops.
    public enum Group: String, CaseIterable, Sendable {
        case code, browser, chat, mail, media, other

        public var title: String {
            switch self {
            case .code: "Code and terminals"
            case .browser: "Browsers"
            case .chat: "Chat"
            case .mail: "Mail and calendar"
            case .media: "Media"
            case .other: "Everything else"
            }
        }
    }

    /// One suggested Desktop: the groups on it and their apps' bundle IDs, in a stable order.
    public struct Desktop: Equatable, Sendable {
        public var number: Int
        public var groups: [Group]
        public var apps: [String]
        public var mode: LayoutMode
    }

    /// Common apps that don't set `LSApplicationCategoryType`, or set one that hides what they are.
    static let known: [String: Group] = [
        "com.apple.Safari": .browser, "com.google.Chrome": .browser, "company.thebrowser.Browser": .browser,
        "org.mozilla.firefox": .browser, "com.brave.Browser": .browser, "com.microsoft.edgemac": .browser,
        "com.vivaldi.Vivaldi": .browser, "com.operasoftware.Opera": .browser, "app.zen-browser.zen": .browser,
        "com.apple.Terminal": .code, "com.mitchellh.ghostty": .code, "com.googlecode.iterm2": .code,
        "dev.warp.Warp-Stable": .code, "net.kovidgoyal.kitty": .code, "org.alacritty": .code, "dev.zed.Zed": .code,
        "com.microsoft.VSCode": .code, "com.todesktop.230313mzl4w4u92": .code, "com.apple.dt.Xcode": .code,
        "com.tinyspeck.slackmacgap": .chat, "com.hnc.Discord": .chat, "com.apple.MobileSMS": .chat,
        "com.microsoft.teams2": .chat, "net.whatsapp.WhatsApp": .chat, "ru.keepcoder.Telegram": .chat,
        "org.whispersystems.signal-desktop": .chat,
        "com.apple.mail": .mail, "com.apple.iCal": .mail, "com.microsoft.Outlook": .mail,
        "com.readdle.SparkDesktop": .mail, "com.flexibits.fantastical2.mac": .mail, "com.superhuman.electron": .mail,
        "com.apple.Music": .media, "com.spotify.client": .media, "com.apple.TV": .media, "com.apple.podcasts": .media,
    ]

    /// An app's group: by bundle ID for apps Spacetile knows, otherwise by its category.
    public static func group(bundleID: String, category: String?) -> Group {
        if let group = known[bundleID] { return group }
        switch category?.replacingOccurrences(of: "public.app-category.", with: "") {
        case "developer-tools": return .code
        case "social-networking": return .chat
        case "music", "video", "entertainment", "photography": return .media
        default: return .other
        }
    }

    /// Groups `apps` (bundle ID, category, window count) onto at most `desktops` Desktops. Groups
    /// past the last Desktop share it. A Desktop with more than four windows stacks them.
    public static func suggest(apps: [(bundleID: String, category: String?, windows: Int)], desktops: Int) -> [Desktop] {
        guard desktops > 0 else { return [] }
        let grouped = Dictionary(grouping: apps.filter { $0.windows > 0 }) { group(bundleID: $0.bundleID, category: $0.category) }
        let used = Group.allCases.filter { grouped[$0] != nil }
        var result: [Desktop] = []
        for (index, group) in used.enumerated() {
            let members = grouped[group]!.sorted { $0.bundleID < $1.bundleID }
            if index < desktops {
                result.append(Desktop(number: index + 1, groups: [group], apps: members.map(\.bundleID), mode: .bsp))
            } else {
                result[desktops - 1].groups.append(group)
                result[desktops - 1].apps += members.map(\.bundleID)
            }
        }
        let counts = Dictionary(apps.map { ($0.bundleID, $0.windows) }, uniquingKeysWith: +)
        for index in result.indices where result[index].apps.reduce(0, { $0 + counts[$1, default: 0] }) > 4 {
            result[index].mode = .stack
        }
        return result
    }

    /// Each suggested Desktop as a profile Space: its apps' windows, `refs` naming them, halved
    /// in turn as BSP would tile them.
    public static func snapshots(_ desktops: [Desktop], refs: [WindowRef], display: String?) -> [SpaceSnapshot] {
        desktops.map { desktop in
            let members = refs.filter { desktop.apps.contains($0.app) }
                .sorted { (desktop.apps.firstIndex(of: $0.app)!, $0.index) < (desktop.apps.firstIndex(of: $1.app)!, $1.index) }
            let tree: LayoutSnapshot? = members.isEmpty ? nil : desktop.mode == .stack ? .tile(members) : dwindle(members, axis: .horizontal)
            return SpaceSnapshot(space: desktop.number, mode: desktop.mode, tree: tree, floating: [], others: [], display: display)
        }
    }

    static func dwindle(_ refs: [WindowRef], axis: Axis) -> LayoutSnapshot {
        guard refs.count > 1 else { return .tile(refs) }
        return .split(axis: axis, ratio: 0.5, first: .tile([refs[0]]),
                      second: dwindle(Array(refs.dropFirst()), axis: axis == .horizontal ? .vertical : .horizontal))
    }
}
