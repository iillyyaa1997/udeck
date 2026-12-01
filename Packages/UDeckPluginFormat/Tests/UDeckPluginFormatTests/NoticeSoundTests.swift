import Foundation
import Testing
@testable import UDeckPluginFormat

/// A notice's own sound, read as leniently as a card's look: whatever a
/// plugin sends becomes a sound uDeck can play.
@Suite("A notice's sound")
struct NoticeSoundTests {
    static func read(_ json: String) throws -> NoticeSound {
        try JSONDecoder().decode(NoticeSound.self, from: Data(json.utf8))
    }

    @Test("a sound as Agents sends it is read as it is, and written back the same")
    func asSent() throws {
        let sound = try Self.read(#"{"mode": "mixolydian", "root": "Bb4", "motif": [1, 3, 2], "rhythm": [1.5, 0.5, 1], "timbre": "marimba", "tempo": 132, "state": "waiting"}"#)
        #expect(sound == NoticeSound(mode: "mixolydian", root: "Bb4", motif: [1, 3, 2], rhythm: [1.5, 0.5, 1],
                                     timbre: "marimba", tempo: 132, state: .waiting))
        #expect(try JSONDecoder().decode(NoticeSound.self, from: JSONEncoder().encode(sound)) == sound)
        let plain = try Self.read(#"{"mode": "major", "root": "D4", "motif": [1, 5], "timbre": "felt", "tempo": 96}"#)
        #expect(plain.rhythm == nil && plain.state == .done, "no rhythm: one beat a step; no state: done")
    }

    @Test("what it cannot use is replaced, never the sound left out")
    func replaced() throws {
        let odd = try Self.read(#"{"mode": "klingon", "root": "H9", "motif": [], "timbre": 3, "tempo": "fast", "state": "asleep"}"#)
        #expect(odd == NoticeSound(mode: "major_pent", root: "C5", motif: [1, 5], timbre: "kalimba", tempo: 128))
        #expect(try Self.read("{}") == odd, "nothing given: the same plain sound")
        #expect(try Self.read(#"{"timbre": "glass"}"#).timbre == "kalimba", "glass is uDeck's own")
    }

    @Test("what is out of range is brought into it")
    func brought() throws {
        let far = try Self.read(#"{"root": "F#9", "motif": [40, -20, 1, 2, 3, 4, 5, 6], "rhythm": [0, 9], "tempo": 900}"#)
        #expect(far.root == "F#6" && far.motif == [15, -6, 1, 2, 3, 4] && far.rhythm == [0.25, 4] && far.tempo == 240)
        #expect(try Self.read(#"{"root": "Eb0", "tempo": 10}"#).root == "Eb2")
        #expect(try Self.read(#"{"tempo": 10}"#).tempo == 60)
    }

    @Test("a note's MIDI number")
    func midi() {
        #expect(NoticeSound.midi("A4") == 69 && NoticeSound.midi("C4") == 60 && NoticeSound.midi("Bb4") == 70)
        #expect(NoticeSound.midi("C#5") == 73 && NoticeSound.midi("Db5") == 73)
        for odd in ["", "4", "H4", "C", "C٣", "c4", "C44"] {
            #expect(NoticeSound.midi(odd) == nil, "\(odd) is not a note")
        }
    }
}
