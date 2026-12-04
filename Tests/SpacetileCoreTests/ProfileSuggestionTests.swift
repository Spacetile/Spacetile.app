import Testing
@testable import SpacetileCore

@Suite struct ProfileSuggestions {
    private let open: [(bundleID: String, category: String?, windows: Int)] = [
        ("com.apple.Safari", "public.app-category.productivity", 2),
        ("dev.zed.Zed", nil, 1),
        ("com.mitchellh.ghostty", "public.app-category.developer-tools", 1),
        ("com.tinyspeck.slackmacgap", "public.app-category.business", 1),
    ]

    @Test func aBrowserEditorTerminalAndSlackGetThreeDesktops() {
        let desktops = ProfileSuggestion.suggest(apps: open, desktops: 6)
        #expect(desktops.map(\.groups) == [[.code], [.browser], [.chat]])
        #expect(desktops[0].apps == ["com.mitchellh.ghostty", "dev.zed.Zed"])
        #expect(desktops.map(\.number) == [1, 2, 3])
        #expect(desktops.allSatisfy { $0.mode == .bsp })
    }

    @Test func groupsPastTheLastDesktopShareIt() {
        let desktops = ProfileSuggestion.suggest(apps: open, desktops: 2)
        #expect(desktops.map(\.groups) == [[.code], [.browser, .chat]])
        #expect(desktops[1].apps == ["com.apple.Safari", "com.tinyspeck.slackmacgap"])
        #expect(ProfileSuggestion.suggest(apps: open, desktops: 0).isEmpty)
    }

    @Test func categoriesSortUnknownApps() {
        #expect(ProfileSuggestion.group(bundleID: "com.example.ide", category: "public.app-category.developer-tools") == .code)
        #expect(ProfileSuggestion.group(bundleID: "com.example.player", category: "public.app-category.music") == .media)
        #expect(ProfileSuggestion.group(bundleID: "com.example.notes", category: "public.app-category.productivity") == .other)
        #expect(ProfileSuggestion.group(bundleID: "com.example.notes", category: nil) == .other)
    }

    @Test func aBusyDesktopStacks() {
        let many: [(bundleID: String, category: String?, windows: Int)] = [("com.apple.Safari", nil, 5)]
        #expect(ProfileSuggestion.suggest(apps: many, desktops: 3).first?.mode == .stack)
    }

    @Test func snapshotsTileEachDesktopsWindows() {
        let desktops = ProfileSuggestion.suggest(apps: open, desktops: 6)
        let refs = [WindowRef(app: "com.apple.Safari", index: 0), WindowRef(app: "com.apple.Safari", index: 1),
                    WindowRef(app: "dev.zed.Zed", index: 0), WindowRef(app: "com.mitchellh.ghostty", index: 0),
                    WindowRef(app: "com.tinyspeck.slackmacgap", index: 0)]
        let spaces = ProfileSuggestion.snapshots(desktops, refs: refs, display: "main")
        #expect(spaces.map(\.space) == [1, 2, 3])
        #expect(spaces[0].tree == .split(axis: .horizontal, ratio: 0.5, first: .tile([refs[3]]), second: .tile([refs[2]])))
        #expect(spaces[1].windows == [refs[0], refs[1]])
        #expect(spaces[2].tree == .tile([refs[4]]))
        #expect(spaces.allSatisfy { $0.display == "main" })
    }
}
