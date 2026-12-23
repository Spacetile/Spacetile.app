import CoreGraphics
import Foundation
import Testing
@testable import SpacetileCore

@Suite struct ReservedEdgesTests {
    let area = CGRect(x: 0, y: 25, width: 1000, height: 800)

    @Test func takesEachSideOffInTopLeftCoordinates() {
        let edges = ReservedEdges(top: 44, right: 10, bottom: 6, left: 220)
        #expect(edges.reserving(from: area) == CGRect(x: 220, y: 69, width: 770, height: 750))
    }

    @Test func ignoresReservationsLeavingTooLittle() {
        #expect(ReservedEdges(right: 301, left: 500).reserving(from: area) == nil)
        #expect(ReservedEdges(right: 300, left: 500).reserving(from: area)?.width == 200)
    }

    @Test func negativeSidesCountAsNone() {
        #expect(ReservedEdges(top: -20).reserving(from: area) == area)
        #expect(ReservedEdges(top: -20).isEmpty)
    }

    @Test func overrideReplacesOnlyTheSidesItSets() {
        let config = ReservedEdges(top: 44, left: 220)
        #expect(config.overridden(by: ReservedEdges(left: 0)) == ReservedEdges(top: 44, left: 0))
    }

    @Test func configMatchesBySignatureBeforeName() throws {
        let json = #"{"reserve": {"LG HDR 4K": {"top": 44}, "7789-23305-1": {"left": 220}}}"#
        let reserve = try JSONDecoder().decode(Reserve.self, from: Data(json.utf8)).reserve
        var settings = Settings.default
        settings.reserve = reserve
        let named = DisplayIdentity(name: "LG HDR 4K")
        let both = DisplayIdentity(name: "LG HDR 4K", vendor: 7789, model: 23305, serial: 1)
        #expect(settings.reservedEdges(on: named) == ReservedEdges(top: 44))
        #expect(settings.reservedEdges(on: both) == ReservedEdges(left: 220))
        #expect(settings.reservedEdges(on: DisplayIdentity(name: "Other")) == ReservedEdges())
    }

    @Test func savingEmptyEdgesRemovesTheEntry() {
        var settings = Settings.default
        settings.setReservedEdges(ReservedEdges(top: 44), on: "a")
        #expect(settings.reserve == ["a": ReservedEdges(top: 44)])
        settings.setReservedEdges(ReservedEdges(top: 0), on: "a")
        #expect(settings.reserve == nil)
    }

    @Test func commandsRoundTrip() {
        for command in [Command.reserve(display: "LG HDR 4K", side: .top, points: 44), .reserve(display: nil, side: .left, points: 12.5),
                        .clearReserved(display: nil), .clearReserved(display: "Built-in Retina Display")] {
            #expect(Command(command.text) == command)
        }
    }

    private struct Reserve: Decodable { let reserve: [String: ReservedEdges] }
}
