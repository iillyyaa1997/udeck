import Foundation
import UDeckPluginFormat

/// Plugins' sounds, rendered once and kept: a chat's sound is the same at
/// every notice, and rendering one takes a tenth of a second or more. An actor,
/// so that rendering is off the main thread.
public actor RenderedSounds {
    /// How many it keeps; the one used longest ago goes first.
    public let limit: Int
    private var kept: [NoticeSound: Data] = [:]
    private var used: [NoticeSound] = []
    /// How many times a sound was rendered — for the tests.
    public private(set) var renders = 0

    public init(limit: Int = 32) {
        self.limit = max(1, limit)
    }

    /// The sound as a WAV file.
    public func wave(_ sound: NoticeSound) -> Data {
        used.removeAll { $0 == sound }
        used.append(sound)
        if let data = kept[sound] { return data }
        let data = SoundSynth.render(sound).wave
        renders += 1
        kept[sound] = data
        while used.count > limit { kept[used.removeFirst()] = nil }
        return data
    }
}
