import Foundation
import Testing
@testable import UDeckCore
import UDeckPluginFormat

/// uDeck's synthesizer of chats' sounds (Q256 «1»): the sounds the operator
/// listened to when he chose, sample for sample — the generator's WAV files
/// (`--analysis/74-sounds/wav`), their length and their samples at seven
/// points read from them.
@Suite("Chats' sounds")
struct SoundSynthTests {
    struct Heard {
        var sound: NoticeSound
        var frames: Int
        var at: [Int]
        var left: [Int]
        var right: [Int]
    }

    /// Six of the sounds he heard: every chat timbre, a rhythm, both states.
    static let heard: [Heard] = [
        Heard(sound: NoticeSound(mode: "major", root: "D4", motif: [1, 5], timbre: "felt", tempo: 96, state: .waiting),
              frames: 68225, at: [100, 1000, 5000, 10000, 20000, 30000, 68125],
              left: [-1306, -2456, 2580, -820, -1601, 2481, 0], right: [-1306, -2456, 2377, -770, -1546, 3049, 1]),
        Heard(sound: NoticeSound(mode: "lydian", root: "F4", motif: [1, 3, 5], timbre: "kalimba", tempo: 120, state: .done),
              frames: 69930, at: [100, 1000, 5000, 10000, 20000, 30000, 69830],
              left: [-7845, -2611, -2163, 5652, 1464, 2617, 0], right: [-7845, -2611, -2361, 5818, 1313, 2830, 0]),
        Heard(sound: NoticeSound(mode: "mixolydian", root: "A4", motif: [1, 2, 4, 5], timbre: "marimba", tempo: 150, state: .waiting),
              frames: 61444, at: [100, 1000, 5000, 10000, 20000, 30000, 61344],
              left: [-499, -43, -1920, -2172, -1957, 5647, -1], right: [-499, -43, -1720, -2292, -1775, 5780, -1]),
        Heard(sound: NoticeSound(mode: "dorian", root: "G4", motif: [1, 4, 5], timbre: "pluck", tempo: 132, state: .done),
              frames: 66072, at: [100, 1000, 5000, 10000, 20000, 30000, 65972],
              left: [-11958, -5400, 756, -1720, 27, -292, 1], right: [-11958, -5400, 1046, -1640, -55, -475, 1]),
        Heard(sound: NoticeSound(mode: "minor_pent", root: "E4", motif: [1, 3, 1], timbre: "softsynth", tempo: 128, state: .done),
              frames: 67156, at: [100, 1000, 5000, 10000, 20000, 30000, 67056],
              left: [-1085, 631, 1774, 4069, 3991, 4447, 1], right: [-1085, 631, 1898, 4254, 4357, 4586, 1]),
        Heard(sound: NoticeSound(mode: "mixolydian", root: "Bb4", motif: [1, 3, 2], rhythm: [1.5, 0.5, 1], timbre: "marimba",
                                 tempo: 132, state: .waiting),
              frames: 57282, at: [100, 1000, 5000, 10000, 20000, 30000, 57182],
              left: [3965, -3042, -2934, -1687, -2223, -2510, 1], right: [3965, -3042, -2910, -1693, -2109, -2667, 1]),
    ]

    static func pcm(_ value: Double) -> Int { max(-32767, min(32767, Int((value * 32767).rounded()))) }

    @Test("the sounds he heard: the same length, the same samples", arguments: heard.indices)
    func sameAsHeard(_ index: Int) {
        let heard = Self.heard[index]
        let sound = SoundSynth.render(heard.sound)
        #expect(sound.left.count == heard.frames, "\(heard.sound.timbre) \(heard.sound.state)")
        for (point, at) in heard.at.enumerated() where at < sound.left.count {
            #expect(abs(Self.pcm(sound.left[at]) - heard.left[point]) <= 1, "left at \(at): \(Self.pcm(sound.left[at])) vs \(heard.left[point])")
            #expect(abs(Self.pcm(sound.right[at]) - heard.right[point]) <= 1, "right at \(at): \(Self.pcm(sound.right[at])) vs \(heard.right[point])")
        }
    }

    @Test("Python's random numbers: the first of seed 0 and of 440")
    func pythonRandom() {
        var zero = PythonRandom(seed: 0)
        #expect(abs(zero.random() - 0.8444218515250481) < 1e-15)
        var other = PythonRandom(seed: 440)
        let first = other.uniform(-1, 1)
        #expect(first > -1 && first < 1)
    }

    @Test("whatever a plugin sends, a sound under −1 dBFS of a second or two")
    func anySound() throws {
        let read = try JSONDecoder().decode(NoticeSound.self, from: Data(#"{"mode": "klingon", "root": "H9", "motif": [], "timbre": 3, "tempo": 900, "state": "waiting"}"#.utf8))
        let extremes = [read, NoticeSound(mode: "minor", root: "C9", motif: [15, 15, 15, 15, 15, 15], timbre: "pluck", tempo: 60),
                        NoticeSound(mode: "major", root: "C0", motif: [-6, -6], rhythm: [4, 4], timbre: "felt", tempo: 60, state: .waiting)]
        for sound in extremes {
            let rendered = SoundSynth.render(sound)
            #expect(rendered.seconds > 0.2 && rendered.seconds < 4, "\(sound): \(rendered.seconds) s")
            #expect((rendered.left + rendered.right).allSatisfy { abs($0) <= pow(10, -1.0 / 20) + 1e-9 }, "\(sound): peaks under −1 dBFS")
            #expect(rendered == SoundSynth.render(sound), "the same sound every time")
        }
    }

    @Test("written as the generator wrote its files: WAV, 16 bits, stereo, 44.1 kHz")
    func wave() throws {
        let heard = Self.heard[0]
        let sound = SoundSynth.render(heard.sound)
        let wave = sound.wave
        func text(_ at: Int) -> String { String(decoding: wave[at ..< at + 4], as: UTF8.self) }
        func number<T: FixedWidthInteger>(_ at: Int, _: T.Type) -> T {
            wave[at ..< at + MemoryLayout<T>.size].enumerated().reduce(T(0)) { $0 | T($1.element) << (8 * $1.offset) }
        }
        #expect(text(0) == "RIFF" && text(8) == "WAVE" && text(12) == "fmt " && text(36) == "data")
        #expect(number(4, UInt32.self) == UInt32(wave.count - 8))
        #expect(number(20, UInt16.self) == 1 && number(22, UInt16.self) == 2, "PCM, two channels")
        #expect(number(24, UInt32.self) == 44_100 && number(34, UInt16.self) == 16)
        #expect(number(40, UInt32.self) == UInt32(heard.frames * 4) && wave.count == 44 + heard.frames * 4)
        for (point, at) in heard.at.enumerated() {
            let left = Int(Int16(bitPattern: number(44 + at * 4, UInt16.self)))
            let right = Int(Int16(bitPattern: number(46 + at * 4, UInt16.self)))
            #expect(abs(left - heard.left[point]) <= 1 && abs(right - heard.right[point]) <= 1, "at \(at)")
        }
    }

    @Test("a sound is rendered once and kept; the one used longest ago goes first")
    func kept() async {
        let sounds = RenderedSounds(limit: 2)
        let (a, b, c) = (Self.heard[0].sound, Self.heard[1].sound, Self.heard[2].sound)
        let first = await sounds.wave(a)
        #expect(await sounds.wave(a) == first)
        #expect(await sounds.renders == 1, "the second time from what was kept")
        _ = await sounds.wave(b)
        _ = await sounds.wave(a)
        _ = await sounds.wave(c)
        #expect(await sounds.renders == 3)
        _ = await sounds.wave(a)
        #expect(await sounds.renders == 3, "a was used after b: b went, a stayed")
        _ = await sounds.wave(b)
        #expect(await sounds.renders == 4)
    }

    /// uDeck's own, as the page's sys-*.wav (Q264 «1»): five of its seven.
    static let ownHeard: [(SoundSynth.Own, frames: Int, left: [Int], right: [Int])] = [
        (.done, 59459, [-512, -1004, -2917, -6860, 3562, 0], [-512, -1004, -2918, -7129, 3809, 0]),
        (.waiting, 59460, [2545, -5026, 2639, -2085, 3119, 0], [2545, -5026, 2606, -2163, 2898, 1]),
        (.update, 62340, [2514, -4964, 2606, 1430, -5652, 0], [2514, -4964, 2574, 1372, -5651, 0]),
        (.pause, 56143, [-4128, 5121, 68, 2185, 1497, 0], [-4128, 5121, 203, 1885, 1169, 0]),
        (.error, 50678, [-4006, -5437, -886, -5942, -2481, 0], [-4006, -5437, -926, -5873, -2634, 1]),
    ]

    @Test("uDeck's own sounds are the ones he heard: the same length, the same samples", arguments: ownHeard.indices)
    func ownAsHeard(_ index: Int) {
        let heard = Self.ownHeard[index]
        let sound = SoundSynth.render(own: heard.0)
        #expect(sound.left.count == heard.frames, "\(heard.0)")
        for (point, at) in [100, 1000, 5000, 10000, 20000, heard.frames - 100].enumerated() where at < sound.left.count {
            #expect(abs(Self.pcm(sound.left[at]) - heard.left[point]) <= 1, "\(heard.0) left at \(at)")
            #expect(abs(Self.pcm(sound.right[at]) - heard.right[point]) <= 1, "\(heard.0) right at \(at)")
        }
    }
}
