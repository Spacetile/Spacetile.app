import CoreGraphics
import Testing
@testable import SpacetileCore

@Suite struct WindowKinds {
    @Test(arguments: [
        // A document window: every button, resizable
        (WindowTraits(bundleID: "com.apple.Safari"), WindowKind.tile),
        // A settings pane: closable, no zoom, no full screen
        (WindowTraits(bundleID: "com.apple.mail", hasFullScreenButton: false, canZoom: false), .float(reason: "a panel")),
        // A window with a disabled zoom button but full screen: still a document window
        (WindowTraits(bundleID: "com.example", canZoom: false), .tile),
        // Chrome's extension popup has a title label; a normal Chrome window doesn't
        (WindowTraits(bundleID: "com.google.Chrome", hasTitleElement: true), .float(reason: "a browser popup")),
        (WindowTraits(bundleID: "com.google.Chrome"), .tile),
        // Safari exposes a title element too, but isn't Chromium
        (WindowTraits(bundleID: "com.apple.Safari", hasTitleElement: true), .tile),
        (WindowTraits(bundleID: "com.apple.calculator"), .float(reason: "a utility")),
        (WindowTraits(bundleID: "com.example", resizable: false), .float(reason: "can't be resized")),
        (WindowTraits(bundleID: "com.example", movable: false), .ignore),
    ])
    func classifies(_ traits: WindowTraits, _ kind: WindowKind) {
        #expect(WindowKind.classify(traits) == kind)
    }

    @Test func aTileRuleTilesPanelsPopupsAndUtilities() {
        for traits in [WindowTraits(bundleID: "com.apple.calculator"),
                       WindowTraits(bundleID: "com.google.Chrome", hasTitleElement: true),
                       WindowTraits(bundleID: "com.example", hasFullScreenButton: false, canZoom: false)] {
            #expect(WindowKind.classify(traits, tiles: true) == .tile)
        }
        // A window that can't be resized can't fill a tile, rule or not
        #expect(WindowKind.classify(WindowTraits(bundleID: "com.example", resizable: false), tiles: true) == .float(reason: "can't be resized"))
    }

    @Test func tileRulesMatchNameOrBundleID() {
        let rules = FloatRules(apps: [], titles: [], tiled: ["Calculator", "com.google.Chrome"])
        #expect(rules.tiles(app: "Calculator", bundleID: "com.apple.calculator"))
        #expect(rules.tiles(app: "Google Chrome", bundleID: "com.google.Chrome"))
        #expect(!rules.tiles(app: "Safari", bundleID: "com.apple.Safari"))
    }

    @Test func aWindowSmallerThanItsTileSitsInTheMiddle() {
        let tile = CGRect(x: 100, y: 0, width: 800, height: 600)
        // A 16:9 window that only grew to the tile's width
        let actual = CGRect(x: 100, y: 0, width: 800, height: 450)
        #expect(actual.isSmaller(than: tile))
        #expect(tile.centring(actual.size) == CGRect(x: 100, y: 75, width: 800, height: 450))
        #expect(!tile.isSmaller(than: tile))
    }
}
