#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// One of uDeck's own sounds a plugin may name for its notice instead of a
/// motif (`"sound": "pause"`; the release after 0.9.39, Q264 «1»): done, needs
/// you, paused at a limit, something broke — in uDeck's own timbre.
public enum UDeckSound: String, Codable, CaseIterable, Sendable {
    case done
    case waiting
    case pause
    case error
}

/// A notice's own sound (the release after 0.9.39; the operator's Q256 «1»):
/// a short motif uDeck synthesizes — a mode, a tonic, a few steps of it, a
/// timbre and a tempo. Agents gives each chat one that fits its name. One
/// motif, two endings: done settles on the tonic below, waiting leaps up and
/// knocks twice.
///
/// Read leniently: a value uDeck cannot use is brought into range or
/// replaced, never a sound left out.
public struct NoticeSound: Codable, Equatable, Hashable, Sendable {
    public enum State: String, Codable, Sendable, CaseIterable {
        /// The work is done: the motif settles on the tonic below, longer and
        /// softer.
        case done
        /// It waits for the person: the motif leaps up and knocks twice, a
        /// little louder.
        case waiting
    }

    /// One of `modes`.
    public var mode: String
    /// The tonic: «F4», «Bb4», «C#5» — of octaves 2 to 6.
    public var root: String
    /// Steps of the mode from 1, the tonic: two to four of them, six at most;
    /// one past the mode is the octave above, 0 and below go under the tonic.
    public var motif: [Int]
    /// Each step's length in beats; none: one each.
    public var rhythm: [Double]?
    /// One of `timbres`.
    public var timbre: String
    /// Beats a minute, 60 to 240.
    public var tempo: Double
    public var state: State

    /// The modes a sound may be in, as semitones above the tonic.
    public static let modes: [String: [Int]] = [
        "major_pent": [0, 2, 4, 7, 9],
        "minor_pent": [0, 3, 5, 7, 10],
        "major": [0, 2, 4, 5, 7, 9, 11],
        "lydian": [0, 2, 4, 6, 7, 9, 11],
        "dorian": [0, 2, 3, 5, 7, 9, 10],
        "mixolydian": [0, 2, 4, 5, 7, 9, 10],
        "minor": [0, 2, 3, 5, 7, 8, 10],
    ]

    /// The timbres a plugin's sound may have. uDeck keeps one more, glass,
    /// for sounds of its own.
    public static let timbres = ["marimba", "kalimba", "felt", "musicbox", "softsynth", "pluck"]

    public init(mode: String, root: String, motif: [Int], rhythm: [Double]? = nil, timbre: String, tempo: Double,
                state: State = .done) {
        self.mode = Self.modes[mode] == nil ? "major_pent" : mode
        if let midi = Self.midi(root) {
            let octave = midi / 12 - 1
            self.root = (2 ... 6).contains(octave) ? root : String(root.dropLast()) + String(min(max(octave, 2), 6))
        } else {
            self.root = "C5"
        }
        let steps = motif.map { min(max($0, -6), 15) }
        self.motif = steps.isEmpty ? [1, 5] : Array(steps.prefix(6))
        self.rhythm = rhythm.map { $0.map { $0.isFinite ? min(max($0, 0.25), 4) : 1 } }
        self.timbre = Self.timbres.contains(timbre) ? timbre : "kalimba"
        self.tempo = tempo.isFinite ? min(max(tempo, 60), 240) : 128
        self.state = state
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(mode: (try? c.decode(String.self, forKey: .mode)) ?? "major_pent",
                  root: (try? c.decode(String.self, forKey: .root)) ?? "C5",
                  motif: (try? c.decode([Int].self, forKey: .motif)) ?? [1, 5],
                  rhythm: (try? c.decodeIfPresent([Double].self, forKey: .rhythm)) ?? nil,
                  timbre: (try? c.decode(String.self, forKey: .timbre)) ?? "kalimba",
                  tempo: (try? c.decode(Double.self, forKey: .tempo)) ?? 128,
                  state: (try? c.decode(State.self, forKey: .state)) ?? .done)
    }

    static let pitches: [String: Int] = ["C": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "F": 5,
                                         "F#": 6, "Gb": 6, "G": 7, "G#": 8, "Ab": 8, "A": 9, "A#": 10, "Bb": 10,
                                         "B": 11]

    /// «F4» → 65, MIDI's number; nil for what is not a note of octaves 0 to 9.
    public static func midi(_ name: String) -> Int? {
        guard let last = name.last, let octave = last.wholeNumberValue, last.isASCII,
              let pitch = pitches[String(name.dropLast())] else { return nil }
        return 12 * (octave + 1) + pitch
    }
}
