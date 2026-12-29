import Testing
@testable import SpacetileCore

@Suite struct CommandParsing {
    @Test(arguments: [
        ("focus west", Command?.some(.focus(.west))),
        ("swap south", .swap(.south)),
        ("border horizontal -100", .moveBorder(.horizontal, -100)),
        ("layout stack", .setLayout(.stack)),
        ("rotate 270", .rotate(.threeQuarter)),
        ("zoom", .toggleZoom),
        ("space 10", .focusSpace(10)),
        ("send 3", .sendToSpace(3)),
        ("stack prev", .cycleStack(forward: false)),
        ("stack up", nil),
        ("capture studio desk", .capture("studio desk")),
        ("load laptop", .load("laptop")),
        ("preselect north", .preselect(.north)),
        ("join east", .join(.east)),
        ("split", .toggleSplit),
        ("space next", .stepSpace(forward: true)),
        ("space last", .lastSpace),
        ("place left", .place(.edge(.west, fraction: nil))),
        ("place right 3/4", .place(.edge(.east, fraction: 0.75))),
        ("place top-left", .place(.corner(vertical: .north, horizontal: .west))),
        ("place center", .place(.center)),
        ("place bottom-right-sixth", .place(.sixth(column: 2, row: 1))),
        ("place left-top", nil),
        ("place left 2", nil),
        ("send next", .sendStep(forward: true)),
        ("pause", .togglePause),
        ("settings", .openSettings),
        ("display next", .focusDisplay(forward: true)),
        ("display prev", .focusDisplay(forward: false)),
        ("send display next", .sendToDisplay(forward: true)),
        ("send display left", nil),
        ("send tab 2", .sendTab(2, follow: false)),
        ("send tab 2 follow", .sendTab(2, follow: true)),
        ("send tab two", nil),
        ("send tab 2 stay", nil),
        ("wrong", .markWrong),
        ("grow", .resize(grow: true)),
        ("pop out", .popOut),
        ("pop in", .popIn),
        ("pop", nil),
        ("reserve top 44", .reserve(display: nil, side: .top, points: 44)),
        ("reserve LG HDR 4K left 220", .reserve(display: "LG HDR 4K", side: .left, points: 220)),
        ("reserve clear", .clearReserved(display: nil)),
        ("reserve Built-in Retina Display clear", .clearReserved(display: "Built-in Retina Display")),
        ("reserve top -5", nil),
        ("reserve middle 44", nil),
        ("reserve top", nil),
        ("ratio", nil),
        ("focus up", nil),
        ("border vertical", nil),
        ("", nil),
    ])
    func parses(text: String, expected: Command?) {
        #expect(Command(text) == expected)
    }
}

@Suite struct MoveTabMenuItems {
    @Test func matchesTheActionOrAKnownTitle() {
        #expect(MoveTabMenuItem.matches(identifier: "moveTabToNewWindow:", title: "Anything"))
        #expect(MoveTabMenuItem.matches(identifier: "MoveTabToNewWindow", title: "Anything"))
        #expect(MoveTabMenuItem.matches(identifier: nil, title: "Move Tab to New Window"))
        #expect(!MoveTabMenuItem.matches(identifier: "mergeAllWindows:", title: "Merge All Windows"))
        #expect(!MoveTabMenuItem.matches(identifier: nil, title: nil))
    }

    @Test func sendTabRoundTripsAndHasATitle() {
        for command in [Command.sendTab(4, follow: false), .sendTab(4, follow: true)] {
            #expect(Command(command.text) == command)
        }
        #expect(KeyAction.title(for: "send tab 4") == "Send tab to Space 4")
        #expect(KeyAction.title(for: "send tab 4 follow") == "Send tab to Space 4 and follow")
    }
}
