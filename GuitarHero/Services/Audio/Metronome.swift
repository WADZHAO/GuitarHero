import Foundation
import AVFoundation
import Combine

@MainActor
final class Metronome: ObservableObject {
    @Published var bpm: Double = 100 {
        didSet { if isRunning { restart() } }
    }
    @Published private(set) var isRunning = false

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format: AVAudioFormat

    init() {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        self.format = format
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
    }

    func start() {
        guard !isRunning else { return }
        guard let buffer = Self.makeBeatBuffer(bpm: bpm, format: format) else { return }
        do {
            try engine.start()
            player.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
            player.play()
            isRunning = true
        } catch {
            stop()
        }
    }

    func stop() {
        if player.isPlaying { player.stop() }
        engine.stop()
        isRunning = false
    }

    func pause() {
        guard isRunning else { return }
        if player.isPlaying { player.pause() }
        isRunning = false
    }

    func resume() {
        guard !isRunning else { return }
        do {
            if !engine.isRunning { try engine.start() }
            player.play()
            isRunning = true
        } catch {
            stop()
        }
    }

    private func restart() {
        stop()
        start()
    }

    /// Builds one beat-length buffer: a brief click at the start, silence for the rest.
    /// `.loops` on `scheduleBuffer` plays it sample-accurately on repeat.
    private static func makeBeatBuffer(bpm: Double, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let sampleRate = format.sampleRate
        let framesPerBeat = AVAudioFrameCount(sampleRate * 60.0 / bpm)
        guard framesPerBeat > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: framesPerBeat),
              let channel = buffer.floatChannelData?[0]
        else { return nil }
        buffer.frameLength = framesPerBeat

        let clickFrames = min(AVAudioFrameCount(sampleRate * 0.025), framesPerBeat)
        let frequency = 1000.0
        let twoPi = 2.0 * Double.pi
        let decayTau = sampleRate * 0.005
        for i in 0..<Int(clickFrames) {
            let t = Double(i) / sampleRate
            let envelope = exp(-Double(i) / decayTau)
            let sample = sin(twoPi * frequency * t) * envelope * 0.5
            channel[i] = Float(sample)
        }
        for i in Int(clickFrames)..<Int(framesPerBeat) {
            channel[i] = 0
        }
        return buffer
    }
}
