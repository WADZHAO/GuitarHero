import AVFoundation
import Combine
import Foundation
import os.log

/// Live tuner: reads from the selected input device, runs `PitchDetector` on
/// each tap buffer, publishes detected note + cents. Owns its own
/// `AVAudioEngine` so it can run alongside `RecordingService` during a session.
@MainActor
final class TunerService: ObservableObject {
    @Published private(set) var pitchHz: Double?
    @Published private(set) var note: PitchDetector.Note?
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var error: String?

    private let engine = AVAudioEngine()
    private let detector: PitchDetector
    private let inputs: AudioInputService

    private static let logger = Logger(subsystem: "com.yiming.GuitarHero", category: "audio.tuner")

    init(inputs: AudioInputService) {
        self.inputs = inputs
        self.detector = PitchDetector()
    }

    func start() {
        guard !engine.isRunning else { return }
        do {
            try inputs.applySelection(to: engine)
            engine.inputNode.removeTap(onBus: 0)
            engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: nil) { [weak self] buffer, _ in
                self?.process(buffer: buffer)
            }
            try engine.start()
            isRunning = true
            error = nil
        } catch {
            self.error = "Tuner couldn't start: \(error.localizedDescription)"
            isRunning = false
        }
    }

    func stop() {
        if engine.isRunning {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        isRunning = false
        pitchHz = nil
        note = nil
    }

    private func process(buffer: AVAudioPCMBuffer) {
        // Sum channels into a temporary mono Float array (multichannel-safe; same
        // reasoning as RecordingService — single-channel reads can land on a silent
        // channel on devices like the Tonemaster Pro).
        guard let inData = buffer.floatChannelData else { return }
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return }
        let chCount = Int(buffer.format.channelCount)
        var mono = [Float](repeating: 0, count: frames)
        for f in 0..<frames {
            var sum: Float = 0
            for c in 0..<chCount { sum += inData[c][f] }
            mono[f] = sum
        }

        let sampleRate = buffer.format.sampleRate
        // Adapt detector to the actual input rate if it differs from default.
        let detector = (sampleRate == self.detector.sampleRate)
            ? self.detector
            : PitchDetector(sampleRate: sampleRate)

        let detected: Double? = mono.withUnsafeBufferPointer { ptr in
            detector.detect(samples: ptr.baseAddress!, count: frames)
        }
        let n = detected.flatMap { PitchDetector.note(forHz: $0) }

        Task { @MainActor in
            self.pitchHz = detected
            self.note = n
        }
    }
}
