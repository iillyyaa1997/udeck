import CryptoKit
import Foundation
import UDeckAgents

/// A chat's own sound (Q256 «1»): the motif uDeck plays when the chat is done
/// or waits for the person — uDeck's `NoticeSound` without its state, which
/// each notice adds. Haiku chooses it by what the chat's name means, in the
/// call that names it, in the chat's first hour; then it stays, as the name
/// does (Q252 «1»). Until then, and whenever a model's sound will not do, the
/// chat sounds as its key's hash says (the samples' approach 4).
public struct ChatSound: Codable, Equatable, Hashable, Sendable {
    public var mode: String
    /// The tonic: «F4», «Bb4» — of octaves 2 to 6.
    public var root: String
    /// Two to four steps of the mode from 1, the tonic.
    public var motif: [Int]
    /// Each step's length in beats; none: one each.
    public var rhythm: [Double]?
    public var timbre: String
    /// Beats a minute.
    public var tempo: Double

    public init(mode: String, root: String, motif: [Int], rhythm: [Double]? = nil, timbre: String, tempo: Double) {
        self.mode = mode
        self.root = root
        self.motif = motif
        self.rhythm = rhythm
        self.timbre = timbre
        self.tempo = tempo
    }

    /// The modes, as uDeck's `NoticeSound.modes` has them.
    static let modes: Set<String> = ["major_pent", "minor_pent", "major", "lydian", "dorian", "mixolydian", "minor"]
    /// A plugin's timbres, as `NoticeSound.timbres` has them — glass is uDeck's own.
    static let timbres = ["marimba", "kalimba", "felt", "musicbox", "softsynth", "pluck"]
    static let pitches: Set<String> = ["C", "C#", "Db", "D", "D#", "Eb", "E", "F", "F#", "Gb", "G", "G#", "Ab", "A", "A#",
                                       "Bb", "B"]

    /// A model's sound, taken only when every field is one uDeck plays as it
    /// is: a mode and a timbre of the lists, a tonic of octaves 2 to 6, two to
    /// four steps between -6 and 15, a rhythm — if any — of a length each step
    /// between a quarter and four beats, a tempo of 60 to 240. Anything else:
    /// nil, and the chat sounds as its hash says — nothing half-mended.
    public static func strict(_ value: JSONValue) -> ChatSound? {
        guard let mode = value["mode"]?.string, modes.contains(mode),
              let root = value["root"]?.string, let octave = root.last?.wholeNumberValue, (2 ... 6).contains(octave),
              pitches.contains(String(root.dropLast())),
              let steps = value["motif"]?.array, (2 ... 4).contains(steps.count),
              let timbre = value["timbre"]?.string, timbres.contains(timbre),
              let tempo = value["tempo"]?.number, (60 ... 240).contains(tempo) else { return nil }
        let motif = steps.compactMap(\.int)
        guard motif.count == steps.count, motif.allSatisfy({ (-6 ... 15).contains($0) }) else { return nil }
        var rhythm: [Double]?
        if let beats = value["rhythm"], beats != .null {
            let lengths = beats.array?.compactMap(\.number) ?? []
            guard lengths.count == motif.count, beats.array?.count == motif.count,
                  lengths.allSatisfy({ (0.25 ... 4).contains($0) }) else { return nil }
            rhythm = lengths
        }
        return ChatSound(mode: mode, root: root, motif: motif, rhythm: rhythm, timbre: timbre, tempo: tempo)
    }

    /// The sound a key's hash gives (the samples' approach 4, `make_sounds.py`
    /// `hashed`, byte for byte): SHA-256 of the key trimmed and lowercased —
    /// a major or minor pentatonic, a tonic of eight, a motif of two to four
    /// steps from the tonic, one of the six timbres, one of three tempos.
    public static func hashed(_ key: String) -> ChatSound {
        let b = Array(SHA256.hash(data: Data(key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().utf8)))
        let length = 2 + Int(b[2]) % 3
        return ChatSound(mode: b[0] % 2 == 0 ? "major_pent" : "minor_pent",
                         root: ["C4", "D4", "E4", "F4", "G4", "A4", "C5", "D5"][Int(b[1]) % 8],
                         motif: [1] + (0 ..< length - 1).map { 1 + Int(b[3 + $0]) % 6 },
                         timbre: timbres[Int(b[8]) % 6],
                         tempo: [112, 128, 144][Int(b[9]) % 3])
    }

    /// The same sound, told apart from `others`: when one of them has its
    /// timbre and its motif both, the next timbre after its own none of them
    /// has with that motif — the same every time for the same sounds.
    public func distinct(from others: [ChatSound]) -> ChatSound {
        let taken = Set(others.filter { $0.motif == motif }.map(\.timbre))
        guard taken.contains(timbre), let index = Self.timbres.firstIndex(of: timbre) else { return self }
        for step in 1 ..< Self.timbres.count {
            let next = Self.timbres[(index + step) % Self.timbres.count]
            if !taken.contains(next) {
                var shifted = self
                shifted.timbre = next
                return shifted
            }
        }
        return self
    }

    /// The fields, as the model is shown them and `notify` carries them.
    public var json: JSONValue {
        var fields: [String: JSONValue] = ["mode": .string(mode), "root": .string(root),
                                           "motif": .array(motif.map { .number(Double($0)) }),
                                           "timbre": .string(timbre), "tempo": .number(tempo)]
        if let rhythm { fields["rhythm"] = .array(rhythm.map { .number($0) }) }
        return .object(fields)
    }

    /// As `notify` carries it: the fields and the ending — `done` or `waiting`.
    public func notice(_ state: String) -> JSONValue {
        guard case .object(var fields) = json else { return json }
        fields["state"] = .string(state)
        return .object(fields)
    }
}
