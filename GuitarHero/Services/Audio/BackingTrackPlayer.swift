import AVFoundation
import Combine
import Foundation
import os.log

/// Plays a backing track through Mac output. Output-only — recording lives in
/// `RecordingService` and runs in parallel during free improv. We don't mix the
/// backing track into the recording (per the spec / M3 decisions).
@MainActor
final class BackingTrackPlayer: ObservableObject {
    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var currentURL: URL?

    private var player: AVAudioPlayer?
    private static let logger = Logger(subsystem: "com.yiming.GuitarHero", category: "audio.backing")

    func play(url: URL) throws {
        stop()
        let p = try AVAudioPlayer(contentsOf: url)
        p.prepareToPlay()
        p.play()
        self.player = p
        self.currentURL = url
        self.isPlaying = true
        Self.logger.info("Backing track playing: \(url.lastPathComponent, privacy: .public)")
    }

    func stop() {
        if let p = player, p.isPlaying { p.stop() }
        player = nil
        isPlaying = false
        currentURL = nil
    }

    func toggle() throws {
        if isPlaying {
            player?.pause()
            isPlaying = false
        } else if let p = player {
            p.play()
            isPlaying = true
        }
    }

    func pause() {
        guard isPlaying, let p = player else { return }
        p.pause()
        isPlaying = false
    }

    func resume() {
        guard !isPlaying, let p = player else { return }
        p.play()
        isPlaying = true
    }
}
