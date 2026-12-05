import AVFoundation
import UDeckCore

/// Plays plugins' own sounds (the release after 0.9.39; the operator's Q256
/// «1»): a notice with a sound goes to macOS silent, and uDeck plays the sound
/// itself. macOS does not play an application's own notification sound
/// reliably — developers report the default sound instead on macOS 13 to 26,
/// on 26.6 with the log's «neither in the collections for system or iTunes
/// tones» (Apple's developer forums, threads 716650, 735329, 839906, read
/// 12-01) — so the sound is not left to it.
@MainActor
public final class NoticeSoundPlayer {
    private let rendered = RenderedSounds()
    /// uDeck's own sounds, rendered once each.
    private var own: [SoundSynth.Own: Data] = [:]
    /// Those playing: a player stops when nothing holds it.
    private var playing: [AVAudioPlayer] = []
    /// How loud, 0…1 of the Mac's volume: the «Звуки» section's (12-05).
    public var volume: () -> Double = { 1 }

    public init() {}

    /// Plays `sound` once it is rendered — at once when it was before.
    public func play(_ sound: NoticeSound) {
        let rendered = rendered
        Task {
            let wave = await rendered.wave(sound)
            start(wave)
        }
    }

    /// Plays one of uDeck's own sounds (Q264 «1») — at once when it was
    /// rendered before.
    public func play(own sound: SoundSynth.Own) {
        if let wave = own[sound] {
            start(wave)
            return
        }
        Task {
            let wave = await Task.detached(priority: .userInitiated) { SoundSynth.render(own: sound).wave }.value
            own[sound] = wave
            start(wave)
        }
    }

    private func start(_ wave: Data) {
        playing.removeAll { !$0.isPlaying }
        do {
            let player = try AVAudioPlayer(data: wave, fileTypeHint: AVFileType.wav.rawValue)
            player.volume = Float(min(max(volume(), 0), 1))
            guard player.play() else {
                DeckLog.plugins.notice("notice sound: not played")
                return
            }
            playing.append(player)
        } catch {
            DeckLog.plugins.notice("notice sound: \(error.localizedDescription, privacy: .public)")
        }
    }
}
