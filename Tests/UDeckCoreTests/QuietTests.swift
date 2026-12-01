import Foundation
import Testing
@testable import UDeckCore

/// «Тихо» in uDeck's menu (Q259 «1»): plugins' notices without a sound.
@Suite("Quiet")
struct QuietTests {
    @Test("«Тихо» is off unless the settings file turns it on, is kept when written, and a value it cannot read is off")
    func quietSwitch() throws {
        #expect(!AppSettings().mutesSounds)
        let on = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"soundsMuted": true}"#.utf8))
        #expect(on.mutesSounds)
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(on)).soundsMuted == true)
        #expect(try JSONDecoder().decode(AppSettings.self, from: Data(#"{"soundsMuted": "yes"}"#.utf8)).soundsMuted == nil,
                "not a switch: off, the rest of the file read")
        #expect(try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8)).soundsMuted == nil)
    }
}
