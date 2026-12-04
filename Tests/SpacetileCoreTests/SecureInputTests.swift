import Testing
@testable import SpacetileCore

@Suite struct SecureInputNotices {
    private let bound = ["alt-2", "alt-shift-2", "ctrl-alt-h", "cmd-alt-l"].compactMap(KeyChord.init)

    @Test func anOptionChordIsHeldUp() {
        #expect(SecureInputNotice.blocks([.alt], bound: bound))
        #expect(SecureInputNotice.blocks([.alt, .shift], bound: bound))
    }

    @Test func chordsWithControlOrCommandStillArrive() {
        #expect(!SecureInputNotice.blocks([.ctrl, .alt], bound: bound))
        #expect(!SecureInputNotice.blocks([.cmd, .alt], bound: bound))
    }

    @Test func onlyBoundModifiersCount() {
        #expect(!SecureInputNotice.blocks([.shift], bound: bound))
        #expect(!SecureInputNotice.blocks([.alt], bound: KeyChord("ctrl-alt-h").map { [$0] } ?? []))
    }

    @Test func namesTheApp() {
        #expect(SecureInputNotice.message(holder: "Safari").hasPrefix("Safari is holding Secure Input"))
        #expect(SecureInputNotice.message(holder: nil).hasPrefix("An app is holding Secure Input"))
    }
}
