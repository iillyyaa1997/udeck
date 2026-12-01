import Foundation
import UDeckPluginFormat

/// uDeck's synthesizer of chats' sounds and its own: a port, step for step,
/// of the generator the operator listened to when he chose (Q256 «1»,
/// `--analysis/74-sounds/make_sounds.py`) — its random numbers too, Python's
/// Mersenne Twister, so that a hammer's noise and a string's pluck are the
/// ones he heard. Pure: events in, stereo samples out at 44.1 kHz.
public enum SoundSynth {
    public static let sampleRate = 44_100
    static let rate = 44_100.0
    /// Every note rings this much shorter than the instrument's own decay.
    static let ring = 0.55
    /// A motif step is `beat / tempo` seconds: tempo 150 → 0.147 s.
    static let beat = 22.0
    /// The longest a motif may take before its ending: a slower one is
    /// played faster. Those he heard took 0.6 s at most.
    static let longestMotif = 1.2
    /// The notes a sound may have, C2 to E7: one beyond goes by octaves into
    /// them — nothing too low to hear on a laptop, nothing shrill.
    static let notes = 36 ... 100

    /// A rendered sound, left and right.
    public struct Sound: Equatable, Sendable {
        public var left: [Double]
        public var right: [Double]
        public var seconds: Double { Double(left.count) / SoundSynth.rate }

        /// A sample as the generator wrote it: 16 bits, ±32767.
        static func pcm(_ value: Double) -> Int16 {
            value.isFinite ? Int16(max(-32767, min(32767, (value * 32767).rounded()))) : 0
        }

        /// The sound as the generator wrote it to a file: WAV, 16-bit PCM,
        /// stereo, 44.1 kHz.
        public var wave: Data {
            let frames = min(left.count, right.count)
            var out = Data(capacity: 44 + frames * 4)
            func put<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { out.append(contentsOf: $0) } }
            out.append(contentsOf: Array("RIFF".utf8))
            put(UInt32(36 + frames * 4))
            out.append(contentsOf: Array("WAVEfmt ".utf8))
            put(UInt32(16))
            put(UInt16(1)) // PCM
            put(UInt16(2))
            put(UInt32(SoundSynth.sampleRate))
            put(UInt32(SoundSynth.sampleRate * 4))
            put(UInt16(4))
            put(UInt16(16))
            out.append(contentsOf: Array("data".utf8))
            put(UInt32(frames * 4))
            for i in 0..<frames {
                put(Self.pcm(left[i]))
                put(Self.pcm(right[i]))
            }
            return out
        }
    }

    // MARK: - Pitch

    static func hz(_ midi: Double) -> Double { 440.0 * pow(2, (midi - 69) / 12) }

    /// A note brought by octaves into `notes`.
    static func heard(_ midi: Int) -> Int {
        var midi = midi
        while midi < notes.lowerBound { midi += 12 }
        while midi > notes.upperBound { midi -= 12 }
        return midi
    }

    /// A scale step from 1; one past the scale is the octave, 0 and below
    /// go under the tonic (Python's floor division).
    static func degree(_ root: Int, _ mode: String, _ step: Int) -> Int {
        let scale = NoticeSound.modes[mode] ?? NoticeSound.modes["major_pent"]!
        let size = scale.count
        let shifted = step - 1
        let octave = Int((Double(shifted) / Double(size)).rounded(.down))
        let index = shifted - octave * size
        return root + 12 * octave + scale[index]
    }

    // MARK: - Events

    struct Event {
        var t: Double
        var instrument: String
        var hz: Double
        var velocity: Double
        var decay: Double = 1
    }

    static func event(_ t: Double, _ instrument: String, _ hz: Double, _ velocity: Double, decay: Double = 1) -> Event {
        Event(t: (t * 10_000).rounded(.toNearestOrEven) / 10_000, instrument: instrument, hz: hz, velocity: velocity, decay: decay)
    }

    /// Done: the motif, then it settles on the tonic below — long, softer.
    /// Waiting: the motif, then a leap up, struck twice — short, brighter.
    static func motif(_ sound: NoticeSound, timbre: String? = nil) -> [Event] {
        let root = NoticeSound.midi(sound.root) ?? 72
        let instrument = timbre ?? sound.timbre
        let size = (NoticeSound.modes[sound.mode] ?? [0]).count
        let rhythm = sound.motif.indices.map { $0 < (sound.rhythm?.count ?? 0) ? sound.rhythm![$0] : 1 }
        let step = min(beat / sound.tempo, longestMotif / rhythm.reduce(0, +))
        func pitch(_ step: Int) -> Double { hz(Double(heard(degree(root, sound.mode, step)))) }
        var t = 0.0
        var out: [Event] = []
        for (index, degreeStep) in sound.motif.enumerated() {
            out.append(event(t, instrument, pitch(degreeStep), 0.85))
            t += step * rhythm[index]
        }
        let last = sound.motif.last ?? 1
        switch sound.state {
        case .done:
            let target = last != 1 ? 1 : 1 - size
            t += step * 0.35
            out.append(event(t, instrument, pitch(target), 0.8, decay: 1.25))
        case .waiting:
            let target = last < size + 1 ? size + 1 : size + 3
            out.append(event(t, instrument, pitch(target), 0.95, decay: 0.7))
            out.append(event(t + step * 0.55, instrument, pitch(target), 1.0, decay: 0.8))
        }
        return out
    }

    /// A plugin's sound, as loud as its state: done −18 dBFS, waiting −16.5.
    public static func render(_ sound: NoticeSound) -> Sound {
        render(motif(sound), loud: sound.state == .waiting ? -16.5 : -18)
    }

    // MARK: - uDeck's own

    /// uDeck's own sounds (the operator's Q264 «1»), in its own timbre — glass,
    /// which no plugin's sound has — at −19 dBFS: five of the seven on the line
    /// of system sounds he listened to (74-sounds, `make_sounds.py` SYSTEM).
    public enum Own: String, CaseIterable, Sendable {
        /// Done: a plugin's notice with no sound of its own and nothing to press.
        case done
        /// Needs you: one with buttons to press.
        case waiting
        /// An update installed.
        case update
        /// A session paused at its account's limit.
        case pause
        /// Something broke.
        case error
    }

    public static func render(own: Own) -> Sound {
        render(events(own), loud: -19)
    }

    static func events(_ own: Own) -> [Event] {
        switch own {
        case .done:
            motif(NoticeSound(mode: "major", root: "C5", motif: [5, 3], timbre: "kalimba", tempo: 140, state: .done),
                  timbre: "glass")
        case .waiting:
            motif(NoticeSound(mode: "major", root: "C5", motif: [1, 5], timbre: "kalimba", tempo: 140, state: .waiting),
                  timbre: "glass")
        case .update:
            line(mode: "major", root: "C5", steps: [1, 3, 5], tempo: 170, velocity: 0.8, hold: 10)
        case .pause:
            line(mode: "minor", root: "C5", steps: [3, 1], tempo: 72, velocity: 0.6)
        case .error:
            notes(["G4", "F#4"], gap: 0.2, velocity: 0.75)
        }
    }

    /// Steps of a mode one after another in glass, and a note held after them.
    static func line(mode: String, root: String, steps: [Int], tempo: Double, velocity: Double, hold: Int? = nil) -> [Event] {
        let tonic = NoticeSound.midi(root) ?? 72
        let step = beat / tempo
        var t = 0.0
        var out: [Event] = []
        for degreeStep in steps {
            out.append(event(t, "glass", hz(Double(degree(tonic, mode, degreeStep))), velocity))
            t += step
        }
        if let hold {
            out.append(event(t + step * 0.3, "glass", hz(Double(degree(tonic, mode, hold))), 0.85, decay: 1.3))
        }
        return out
    }

    /// Notes by name in glass, `gap` seconds apart.
    static func notes(_ names: [String], gap: Double, velocity: Double, decay: Double = 0.8) -> [Event] {
        names.enumerated().map { index, name in
            event(Double(index) * gap, "glass", hz(Double(NoticeSound.midi(name) ?? 72)), velocity, decay: decay)
        }
    }

    // MARK: - Instruments

    typealias Partial = (ratio: Double, amplitude: Double, tau: Double)

    /// Decaying sine partials.
    static func oscillators(_ freq: Double, _ length: Double, _ partials: [Partial], attack: Double, velocity: Double) -> [Double] {
        let n = Int(length * rate)
        var out = [Double](repeating: 0, count: n)
        for partial in partials {
            let f = freq * partial.ratio
            if f >= rate * 0.45 || partial.amplitude <= 0 { continue }
            let w = 2 * Double.pi * f / rate
            let c = cos(w), s = sin(w)
            let k = exp(-1.0 / (partial.tau * rate))
            var x = 1.0, y = 0.0, e = partial.amplitude * velocity
            for i in 0..<n {
                out[i] += e * y
                (x, y) = (x * c - y * s, x * s + y * c)
                e *= k
                if e < 1e-6 { break }
            }
        }
        ramp(&out, attack)
        return out
    }

    static func ramp(_ out: inout [Double], _ attack: Double) {
        let na = max(1, Int(attack * rate))
        for i in 0..<min(na, out.count) { out[i] *= Double(i) / Double(na) }
    }

    static func noise(_ seconds: Double, _ velocity: Double, seed: Int, smooth: Double = 0.35, high: Bool = true) -> [Double] {
        var random = PythonRandom(seed: seed)
        let n = Int(seconds * rate)
        var out = [Double](repeating: 0, count: n)
        var lp = 0.0
        for i in 0..<n {
            let x = random.uniform(-1, 1)
            lp += smooth * (x - lp)
            out[i] = velocity * (high ? x - lp : lp) * (1 - Double(i) / Double(n))
        }
        return out
    }

    static func add(_ dst: inout [Double], _ src: [Double], at: Int = 0) {
        let end = min(dst.count, at + src.count)
        guard at < end else { return }
        for i in at..<end { dst[i] += src[i - at] }
    }

    static func instrument(_ name: String, _ f: Double, _ velocity: Double, decay: Double) -> [Double] {
        switch name {
        case "marimba":
            var out = oscillators(f, 1.3, [(1, 1.0, 0.27 * decay), (3.93, 0.28, 0.06 * decay), (9.2, 0.07, 0.02)],
                                  attack: 0.0015, velocity: velocity)
            add(&out, noise(0.002, 0.06 * velocity, seed: Int(f)))
            return out
        case "felt":
            let b = 0.00035
            let partials: [Partial] = (1...7).map { n in
                let n = Double(n)
                return (n * (1 + b * n * n).squareRoot(), 1 / pow(n, 1.5), 0.55 * decay / pow(n, 0.8))
            }
            var out = oscillators(f, 1.7, partials, attack: 0.005, velocity: velocity * 0.8)
            add(&out, noise(0.008, 0.05 * velocity, seed: Int(f) + 1, smooth: 0.08, high: false))
            return out
        case "musicbox":
            return oscillators(f, 1.4, [(1, 1.0, 0.4 * decay), (2, 0.12, 0.2 * decay), (4.2, 0.1, 0.04), (3, 0.04, 0.12)],
                               attack: 0.001, velocity: velocity)
        case "softsynth":
            var out = [Double](repeating: 0, count: Int(1.3 * rate))
            for cents in [-4.0, 4.0] {
                let g = f * pow(2, cents / 1200)
                let partials: [Partial] = (1...9).map { n in
                    let n = Double(n)
                    return (n, 0.5 / n, 0.35 * decay / pow(n, 0.6))
                }
                add(&out, oscillators(g, 1.3, partials, attack: 0.012, velocity: velocity * 0.6))
            }
            return out
        case "pluck":
            return pluck(f, velocity, decay: decay)
        case "glass":
            return glass(f, velocity, decay: decay)
        default: // kalimba
            return oscillators(f, 1.5, [(1, 1.0, 0.38 * decay), (5.95, 0.2, 0.05), (2.0, 0.05, 0.2 * decay), (12.1, 0.035, 0.015)],
                               attack: 0.001, velocity: velocity)
        }
    }

    /// Karplus-Strong, a fractional delay by linear interpolation.
    static func pluck(_ f: Double, _ velocity: Double, decay: Double) -> [Double] {
        let n = Int(1.4 * rate)
        let delay = rate / f - 0.5
        let whole = Int(delay)
        let frac = delay - Double(whole)
        let gain = exp(-1.0 / (0.35 * decay * f))
        var random = PythonRandom(seed: Int(f * 10))
        var excitation = (0..<(whole + 2)).map { _ in random.uniform(-1, 1) }
        for _ in 0..<3 {
            // Python's exc[i - 1] at i = 0 is the last one.
            let before = excitation
            excitation = before.indices.map { i in (before[i] + before[i == 0 ? before.count - 1 : i - 1]) * 0.5 }
        }
        let mean = excitation.reduce(0, +) / Double(excitation.count)
        excitation = excitation.map { $0 - mean }
        var y = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let x = i < excitation.count ? excitation[i] : 0
            let a = i >= whole ? y[i - whole] : 0
            let b = i >= whole + 1 ? y[i - whole - 1] : 0
            let c = i >= whole + 2 ? y[i - whole - 2] : 0
            y[i] = x + gain * ((1 - frac) * 0.5 * (a + b) + frac * 0.5 * (b + c))
        }
        var px = 0.0, py = 0.0
        for i in 0..<n {
            let value = y[i]
            let out = value - px + 0.995 * py
            px = value
            py = out
            y[i] = out
        }
        let peak = y.map(abs).max() ?? 1
        var out = y.map { $0 / (peak == 0 ? 1 : peak) * velocity }
        ramp(&out, 0.001)
        return out
    }

    /// uDeck's own timbre, kept for its own sounds: soft FM glass with a bell
    /// shimmer.
    static func glass(_ f: Double, _ velocity: Double, decay: Double) -> [Double] {
        let length = 1.9 * min(1.0, decay + 0.2)
        let n = Int(length * rate)
        var out = [Double](repeating: 0, count: n)
        let wc = 2 * Double.pi * f / rate, wm = 2 * Double.pi * 3.0 * f / rate
        let ampK = exp(-1 / (0.5 * decay * rate)), indexK = exp(-1 / (0.11 * rate))
        var amp = velocity, index = 1.6
        for i in 0..<n {
            out[i] = amp * sin(wc * Double(i) + index * sin(wm * Double(i)))
            amp *= ampK
            index *= indexK
        }
        add(&out, oscillators(f, length, [(2.76, 0.16, 0.3 * decay), (5.4, 0.05, 0.08)], attack: 0.003, velocity: velocity))
        ramp(&out, 0.003)
        return out
    }

    // MARK: - Mixing

    static func reverb(_ x: [Double], wet: Double = 0.22, room: Double = 0.65, damp: Double = 0.35, spread: Int = 0) -> [Double] {
        let n = x.count
        var acc = [Double](repeating: 0, count: n)
        for comb in [1116, 1188, 1277, 1356, 1422, 1491] {
            let d = comb + spread
            var buffer = [Double](repeating: 0, count: d)
            var store = 0.0
            var j = 0
            for i in 0..<n {
                let y = buffer[j]
                store = y * (1 - damp) + store * damp
                buffer[j] = x[i] * 0.015 + store * room
                acc[i] += y
                j = j + 1 < d ? j + 1 : 0
            }
        }
        for pass in [556, 441, 341] {
            let d = pass + spread
            var buffer = [Double](repeating: 0, count: d)
            var j = 0
            for i in 0..<n {
                let b = buffer[j]
                let y = -acc[i] + b
                buffer[j] = acc[i] + b * 0.5
                acc[i] = y
                j = j + 1 < d ? j + 1 : 0
            }
        }
        return (0..<n).map { x[$0] + wet * acc[$0] }
    }

    /// The events mixed, given a room, its loudest 100 ms brought to `loud`
    /// dBFS with peaks under −1 dBFS, its silent tail trimmed and faded.
    static func render(_ events: [Event], loud: Double) -> Sound {
        let end = (events.map(\.t).max() ?? 0) + 1.9
        var mono = [Double](repeating: 0, count: Int(end * rate))
        for e in events {
            var note = Array(instrument(e.instrument, e.hz, e.velocity, decay: e.decay * ring).prefix(Int(1.0 * rate)))
            let tail = min(note.count, Int(0.2 * rate))
            if tail > 1 {
                for i in 1..<tail { note[note.count - i] *= 0.5 - 0.5 * cos(Double.pi * Double(i) / Double(tail)) }
            }
            add(&mono, note, at: Int(e.t * rate))
        }
        var left = reverb(mono), right = reverb(mono, spread: 23)
        let window = Int(0.1 * rate)
        var best = 0.0, sum = 0.0
        for i in mono.indices {
            sum += mono[i] * mono[i]
            if i >= window { sum -= mono[i - window] * mono[i - window] }
            best = max(best, sum)
        }
        let rms = (best / Double(window)).squareRoot()
        var gain = pow(10, loud / 20) / (rms == 0 ? 1e-9 : rms)
        let peak = max(left.map(abs).max() ?? 0, right.map(abs).max() ?? 0) * gain
        let ceiling = pow(10, -1.0 / 20)
        if peak > ceiling { gain *= ceiling / peak }
        left = left.map { $0 * gain }
        right = right.map { $0 * gain }
        let threshold = pow(10, -62.0 / 20)
        var last = left.count - 1
        while last > 0, abs(left[last]) < threshold, abs(right[last]) < threshold { last -= 1 }
        last = min(left.count, last + Int(0.02 * rate))
        left = Array(left.prefix(last))
        right = Array(right.prefix(last))
        let fade = Int(0.05 * rate)
        if min(fade, last) > 1 {
            for i in 1..<min(fade, last) {
                let g = Double(i) / Double(fade)
                left[left.count - i] *= g
                right[right.count - i] *= g
            }
        }
        return Sound(left: left, right: right)
    }
}

/// Python's `random.Random(seed)` — MT19937 seeded from an integer by
/// `init_by_array`, `random()` from 53 bits of two draws, `uniform(a, b)` —
/// for the generator's noise to be the one the operator heard.
struct PythonRandom {
    private var state = [UInt32](repeating: 0, count: 624)
    private var index = 625

    init(seed: Int) {
        var key: [UInt32] = []
        var value = UInt64(abs(seed))
        repeat {
            key.append(UInt32(value & 0xFFFF_FFFF))
            value >>= 32
        } while value > 0
        seedArray(key)
    }

    private mutating func seedInteger(_ s: UInt32) {
        state[0] = s
        for i in 1..<624 {
            state[i] = 1_812_433_253 &* (state[i - 1] ^ (state[i - 1] >> 30)) &+ UInt32(i)
        }
        index = 624
    }

    private mutating func seedArray(_ key: [UInt32]) {
        seedInteger(19_650_218)
        var i = 1, j = 0
        for _ in 0..<max(624, key.count) {
            state[i] = (state[i] ^ ((state[i - 1] ^ (state[i - 1] >> 30)) &* 1_664_525)) &+ key[j] &+ UInt32(j)
            i += 1
            j += 1
            if i >= 624 { state[0] = state[623]; i = 1 }
            if j >= key.count { j = 0 }
        }
        for _ in 0..<623 {
            state[i] = (state[i] ^ ((state[i - 1] ^ (state[i - 1] >> 30)) &* 1_566_083_941)) &- UInt32(i)
            i += 1
            if i >= 624 { state[0] = state[623]; i = 1 }
        }
        state[0] = 0x8000_0000
        index = 624
    }

    private mutating func next() -> UInt32 {
        if index >= 624 {
            for k in 0..<624 {
                let y = (state[k] & 0x8000_0000) | (state[(k + 1) % 624] & 0x7FFF_FFFF)
                state[k] = state[(k + 397) % 624] ^ (y >> 1) ^ ((y & 1) != 0 ? 0x9908_B0DF : 0)
            }
            index = 0
        }
        var y = state[index]
        index += 1
        y ^= y >> 11
        y ^= (y << 7) & 0x9D2C_5680
        y ^= (y << 15) & 0xEFC6_0000
        y ^= y >> 18
        return y
    }

    mutating func random() -> Double {
        let a = Double(next() >> 5), b = Double(next() >> 6)
        return (a * 67_108_864.0 + b) * (1.0 / 9_007_199_254_740_992.0)
    }

    mutating func uniform(_ a: Double, _ b: Double) -> Double { a + (b - a) * random() }
}
