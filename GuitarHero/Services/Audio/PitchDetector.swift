import Accelerate
import Foundation

/// Single-shot pitch detector for monophonic guitar input. Uses autocorrelation
/// with parabolic interpolation around the peak. No external dependencies.
nonisolated final class PitchDetector: Sendable {
    let sampleRate: Double
    let minLag: Int       // shorter lag = higher Hz
    let maxLag: Int       // longer lag = lower Hz
    let analysisFrames: Int
    let silenceThreshold: Float

    init(
        sampleRate: Double = 44_100,
        minHz: Double = 70,    // a hair below low E (82 Hz)
        maxHz: Double = 1320,  // ~12th-fret high E (1318 Hz)
        analysisFrames: Int = 2048,
        silenceThreshold: Float = 0.01
    ) {
        self.sampleRate = sampleRate
        self.minLag = Int(sampleRate / maxHz)
        self.maxLag = Int(sampleRate / minHz)
        self.analysisFrames = analysisFrames
        self.silenceThreshold = silenceThreshold
    }

    /// Detect fundamental frequency in `samples`. Returns nil if too quiet or
    /// no clear pitch (autocorr peak below threshold).
    func detect(samples: UnsafePointer<Float>, count: Int) -> Double? {
        let n = min(count, analysisFrames)
        guard n > 2 * maxLag else { return nil }

        // Quick silence gate.
        var sumSq: Float = 0
        vDSP_svesq(samples, 1, &sumSq, vDSP_Length(n))
        let rms = (sumSq / Float(n)).squareRoot()
        if rms < silenceThreshold { return nil }

        // Autocorrelation across lag range. r[i] = Σ samples[j] * samples[j+lag]
        let lagCount = maxLag - minLag + 1
        var r = [Float](repeating: 0, count: lagCount)
        for lag in minLag...maxLag {
            var dot: Float = 0
            vDSP_dotpr(
                samples, 1,
                samples.advanced(by: lag), 1,
                &dot,
                vDSP_Length(n - lag)
            )
            r[lag - minLag] = dot
        }

        // Find peak.
        var peakValue: Float = 0
        var peakIndex: vDSP_Length = 0
        vDSP_maxvi(r, 1, &peakValue, &peakIndex, vDSP_Length(lagCount))
        guard peakValue > 0 else { return nil }

        // Confidence: peak should be a meaningful fraction of zero-lag energy.
        // Compute r[0] separately (full correlation, lag=0).
        var zeroLag: Float = 0
        vDSP_dotpr(samples, 1, samples, 1, &zeroLag, vDSP_Length(n))
        if zeroLag <= 0 || peakValue / zeroLag < 0.3 { return nil }

        // Parabolic interpolation around the peak for sub-sample accuracy.
        let i = Int(peakIndex)
        var refinedLag = Double(i + minLag)
        if i > 0 && i < lagCount - 1 {
            let y1 = r[i - 1], y2 = r[i], y3 = r[i + 1]
            let denom = y1 - 2 * y2 + y3
            if abs(denom) > 1e-9 {
                let p = 0.5 * Double(y1 - y3) / Double(denom)
                refinedLag = Double(i + minLag) + p
            }
        }
        guard refinedLag > 0 else { return nil }
        return sampleRate / refinedLag
    }

    // MARK: - Note name conversion

    struct Note: Sendable, Hashable {
        let name: String   // "C", "C#", ...
        let octave: Int    // standard scientific pitch notation
        let cents: Int     // -50 ... +50 deviation from equal-temperament
    }

    static func note(forHz hz: Double) -> Note? {
        guard hz > 0, hz.isFinite else { return nil }
        let midiExact = 69.0 + 12.0 * log2(hz / 440.0)
        let midi = Int(midiExact.rounded())
        let cents = Int(((midiExact - Double(midi)) * 100).rounded())
        let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
        let n = ((midi % 12) + 12) % 12
        let octave = (midi / 12) - 1
        return Note(name: names[n], octave: octave, cents: cents)
    }
}
