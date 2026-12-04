import Testing
@testable import SpacetileCore

private let chrome0 = WindowRef(app: "chrome", index: 0)
private let chrome1 = WindowRef(app: "chrome", index: 1)
private let zed0 = WindowRef(app: "zed", index: 0)
private let zed1 = WindowRef(app: "zed", index: 1)

@Suite struct WindowHints {
    @Test func appsReopeningWindowsInAnotherOrderGoBackToTheirOwnDesktops() {
        // Captured: chrome#0 "Work" on Desktop 1, chrome#1 "Personal" on Desktop 2; zed#0 api on 1, zed#1 site on 2
        let refs: [(ref: WindowRef, space: Int?)] = [(chrome0, 1), (chrome1, 2), (zed0, 1), (zed1, 2)]
        let hints = [chrome0.key: WindowHint(document: nil, title: "Work"), chrome1.key: WindowHint(document: nil, title: "Personal"),
                     zed0.key: WindowHint(document: "/code/api", title: "api"), zed1.key: WindowHint(document: "/code/site", title: "site")]
        // Reopened the other way round, all on Desktop 3
        let windows = [(id: WindowID(10), app: "chrome", space: 3), (11, "chrome", 3), (20, "zed", 3), (21, "zed", 3)]
        let live: [WindowID: WindowHint] = [10: .init(document: nil, title: "Personal"), 11: .init(document: nil, title: "Work"),
                                            20: .init(document: "/code/site", title: "site — Edited"), 21: .init(document: "/code/api", title: "api")]
        let matched = WindowRef.match(refs, to: windows, hints: hints, live: live)
        #expect(matched == [chrome0: 11, chrome1: 10, zed0: 21, zed1: 20])
        // Without hints, opening order decides, as before
        #expect(WindowRef.match(refs, to: windows) == [chrome0: 10, chrome1: 11, zed0: 20, zed1: 21])
    }

    @Test func aDocumentBeatsATitle() {
        let refs: [(ref: WindowRef, space: Int?)] = [(zed0, 1), (zed1, 2)]
        // zed#0 had no document; zed#1 had /a. Both live windows are titled "notes"
        let hints = [zed0.key: WindowHint(document: nil, title: "notes"), zed1.key: WindowHint(document: "/a", title: "notes")]
        let live: [WindowID: WindowHint] = [1: .init(document: "/a", title: "notes"), 2: .init(document: nil, title: "notes")]
        let matched = WindowRef.match(refs, to: [(1, "zed", 5), (2, "zed", 5)], hints: hints, live: live)
        #expect(matched == [zed1: 1, zed0: 2])
    }

    @Test func windowsWithNoMatchFallBackToOrder() {
        let refs: [(ref: WindowRef, space: Int?)] = [(chrome0, 1), (chrome1, 2)]
        let hints = [chrome0.key: WindowHint(document: nil, title: "Gone"), chrome1.key: WindowHint(document: nil, title: "Work")]
        let live: [WindowID: WindowHint] = [10: .init(document: nil, title: "Work"), 11: .init(document: nil, title: "New tab")]
        #expect(WindowRef.match(refs, to: [(10, "chrome", 3), (11, "chrome", 3)], hints: hints, live: live) == [chrome1: 10, chrome0: 11])
    }

    @Test func titlesLoseUnsavedChangeMarkers() {
        #expect(WindowHint.normalize("Report.md — Edited") == "Report.md")
        #expect(WindowHint.normalize("• main.swift") == "main.swift")
        #expect(WindowHint.normalize("notes.txt *") == "notes.txt")
        #expect(WindowHint(document: nil, title: "  ").title == nil)
    }

    @Test func onlyAppsWithSeveralWindowsKeepHints() {
        let refs: [WindowID: WindowRef] = [1: chrome0, 2: chrome1, 3: zed0]
        let live: [WindowID: WindowHint] = [1: .init(document: nil, title: "Work"), 2: .init(document: nil, title: "Personal"),
                                            3: .init(document: "/code", title: "code")]
        #expect(Set(WindowHint.kept(refs: refs, live: live).keys) == ["chrome#0", "chrome#1"])
    }

    @Test func hintsFollowARenumberedProfile() {
        // The designer deleted chrome#0, so chrome#1 becomes chrome#0
        let profile = Profile(name: "p", display: nil, spaces: [SpaceSnapshot(space: 1, mode: .bsp, tree: .tile([chrome1]), floating: [], others: [])])
        let (renumbered, mapping) = profile.renumberedWithMapping()
        #expect(renumbered.spaces[0].windows == [chrome0])
        let hints = [chrome0.key: WindowHint(document: nil, title: "Old"), chrome1.key: WindowHint(document: nil, title: "Kept")]
        #expect(WindowHint.remap(hints, mapping) == [chrome0.key: WindowHint(document: nil, title: "Kept")])
    }
}
