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

    @Test("the sounds' loudness: 45% unless chosen, kept when written, within 0…1, a value it cannot read is the default (12-05)")
    func loudness() throws {
        #expect(AppSettings().soundVolume == 0.45)
        let chosen = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"noticeVolume": 0.2}"#.utf8))
        #expect(chosen.soundVolume == 0.2)
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(chosen)).noticeVolume == 0.2)
        #expect(try JSONDecoder().decode(AppSettings.self, from: Data(#"{"noticeVolume": 3}"#.utf8)).soundVolume == 1)
        #expect(try JSONDecoder().decode(AppSettings.self, from: Data(#"{"noticeVolume": -1}"#.utf8)).soundVolume == 0)
        #expect(try JSONDecoder().decode(AppSettings.self, from: Data(#"{"noticeVolume": "loud"}"#.utf8)).noticeVolume == nil,
                "not a number: the default, the rest of the file read")
    }
}
