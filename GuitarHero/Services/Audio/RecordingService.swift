import Foundation
import AVFoundation
import os.log

enum RecordingError: Error {
    case alreadyRecording
    case invalidInputFormat
    case fileCreationFailed
}

/// Atomic counter used by the recorder's tap callback. The closure runs on the
/// audio thread so we can't touch `self` for the count without isolation.
private final class TapCounter: @unchecked Sendable {
    private var n: Int = 0
    private let lock = NSLock()
    func next() -> Int {
        lock.lock(); defer { lock.unlock() }
        n += 1
        return n
    }
}

/// Records the selected audio input to a `.m4a` (AAC, 128 kbps, mono, 44.1 kHz).
///
/// Pipeline:
///   inputNode (N-channel, device's native rate)
///        │ tap (format=nil → device's natural multi-channel format)
///        ▼
///   manual sum-to-mono per buffer
///        │
///        ▼ optional sample-rate conversion (mono→mono via AVAudioConverter)
///        ▼
///   AVAudioFile (.m4a, mono Float32 44.1 kHz)
///
/// We tried `AVAudioMixerNode` to do the N→1 downmix; on multi-channel USB
/// interfaces (Fender Tonemaster Pro presents 4 channels) it produced silence,
/// likely defaulting to channel 0. Manual summing across all channels guarantees
/// we capture whichever channel(s) carry signal.
final class RecordingService {
    private let engine = AVAudioEngine()
    private let inputs: AudioInputService
    private(set) var currentURL: URL?

    private static let logger = Logger(subsystem: "com.yiming.GuitarHero", category: "audio.recorder")

    init(inputs: AudioInputService) {
        self.inputs = inputs
    }

    var isRecording: Bool { engine.isRunning }

    /// Ask macOS for microphone permission (TCC). Returns true if access is allowed,
    /// false if the user denied it (or it's restricted). The first call shows the
    /// system prompt; subsequent calls return the cached status synchronously.
    /// Must be awaited *before* `start()`, since `AVAudioEngine` itself doesn't
    /// reliably trigger the prompt on macOS.
    static func requestMicrophoneAuthorization() async -> Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        Self.logger.debug("Mic auth status before request: \(String(describing: status), privacy: .public)")
        switch status {
        case .authorized: return true
        case .denied, .restricted: return false
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .audio)
            Self.logger.debug("Mic auth requestAccess returned: \(granted, privacy: .public)")
            return granted
        @unknown default: return false
        }
    }

    static var isMicrophoneDenied: Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        return status == .denied || status == .restricted
    }

    /// Start recording to ~/Documents/GuitarPractice/Recordings/YYYY-MM-DD/session-HHMMSS.m4a.
    @MainActor
    @discardableResult
    func start() throws -> URL {
        try startWithFilenamePrefix("session")
    }

    /// Same as `start()` but lets the caller customise the filename prefix
    /// (e.g. "session", "phrase", "jam").
    @MainActor
    @discardableResult
    func startWithFilenamePrefix(_ prefix: String) throws -> URL {
        guard !isRecording else { throw RecordingError.alreadyRecording }
        try inputs.applySelection(to: engine)

        let inputFormat = engine.inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw RecordingError.invalidInputFormat
        }

        let url = try Self.makeRecordingURL(prefix: prefix)
        let fileSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100.0,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 128_000,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]
        let file = try AVAudioFile(forWriting: url, settings: fileSettings)
        let fileFormat = file.processingFormat  // Float32, 44.1 kHz, mono, non-interleaved

        // Mono float32 at the input's sample rate — destination of our manual channel sum.
        guard let monoInputFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: inputFormat.sampleRate,
            channels: 1,
            interleaved: false
        ) else { throw RecordingError.invalidInputFormat }

        let resampler: AVAudioConverter? = (inputFormat.sampleRate == fileFormat.sampleRate)
            ? nil
            : AVAudioConverter(from: monoInputFormat, to: fileFormat)

        engine.inputNode.removeTap(onBus: 0)
        #if DEBUG
        let bufferCounter = TapCounter()
        #endif
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: nil) { buffer, _ in
            // Manual N→1 downmix.
            guard let mono = Self.sumChannelsToMono(buffer, monoFormat: monoInputFormat) else { return }

            #if DEBUG
            // Periodic per-channel RMS so we can see which input channels actually carry signal.
            let n = bufferCounter.next()
            if n == 1 || n % 50 == 0 {
                let perChannel = Self.perChannelRMS(of: buffer)
                let monoRMS = Self.rms(of: mono)
                let perChStr = perChannel
                    .enumerated()
                    .map { "ch\($0.offset)=\(String(format: "%.5f", $0.element))" }
                    .joined(separator: " ")
                Self.logger.debug("Tap #\(n) frames=\(buffer.frameLength) [\(perChStr, privacy: .public)] mono=\(monoRMS, format: .fixed(precision: 5))")
            }
            #endif

            // Resample mono → file format if needed; otherwise write directly.
            let toWrite: AVAudioPCMBuffer
            if let resampler {
                guard let r = Self.resample(mono, to: fileFormat, using: resampler) else { return }
                toWrite = r
            } else {
                toWrite = mono
            }
            do { try file.write(from: toWrite) }
            catch { Self.logger.error("Write error: \(String(describing: error), privacy: .public)") }
        }

        try engine.start()
        currentURL = url
        Self.logger.info("""
            Recording started: \(url.path, privacy: .public) | \
            input ch=\(inputFormat.channelCount) sr=\(inputFormat.sampleRate) | \
            file ch=\(fileFormat.channelCount) sr=\(fileFormat.sampleRate) | \
            resample=\(resampler != nil)
            """)
        return url
    }

    private static func rms(of buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData else { return 0 }
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return 0 }
        let channels = Int(buffer.format.channelCount)
        var sumSq: Float = 0
        for c in 0..<channels {
            let ptr = data[c]
            for i in 0..<frames {
                let s = ptr[i]
                sumSq += s * s
            }
        }
        return (sumSq / Float(frames * channels)).squareRoot()
    }

    private static func perChannelRMS(of buffer: AVAudioPCMBuffer) -> [Float] {
        guard let data = buffer.floatChannelData else { return [] }
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return [] }
        let channels = Int(buffer.format.channelCount)
        var out: [Float] = []
        out.reserveCapacity(channels)
        for c in 0..<channels {
            let ptr = data[c]
            var sumSq: Float = 0
            for i in 0..<frames { let s = ptr[i]; sumSq += s * s }
            out.append((sumSq / Float(frames)).squareRoot())
        }
        return out
    }

    /// Sum every input channel into a single mono buffer at the same sample rate.
    /// Multi-channel USB interfaces vary on which channel(s) carry signal; summing
    /// captures whatever is there without making layout assumptions.
    private static func sumChannelsToMono(
        _ buffer: AVAudioPCMBuffer, monoFormat: AVAudioFormat
    ) -> AVAudioPCMBuffer? {
        let frameLen = Int(buffer.frameLength)
        let chCount = Int(buffer.format.channelCount)
        guard frameLen > 0, chCount > 0,
              let inData = buffer.floatChannelData,
              let mono = AVAudioPCMBuffer(pcmFormat: monoFormat, frameCapacity: AVAudioFrameCount(frameLen)),
              let outData = mono.floatChannelData?[0]
        else { return nil }
        mono.frameLength = AVAudioFrameCount(frameLen)
        for f in 0..<frameLen {
            var sum: Float = 0
            for c in 0..<chCount { sum += inData[c][f] }
            outData[f] = sum
        }
        return mono
    }

    /// Mono → mono sample-rate conversion using `AVAudioConverter`. Only used when
    /// the input device's rate doesn't match the file's 44.1 kHz target.
    private static func resample(
        _ buffer: AVAudioPCMBuffer, to format: AVAudioFormat, using converter: AVAudioConverter
    ) -> AVAudioPCMBuffer? {
        let ratio = format.sampleRate / buffer.format.sampleRate
        let outCapacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 1024)
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: outCapacity) else { return nil }
        var consumed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if consumed { status.pointee = .noDataNow; return nil }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil ? out : nil
    }

    @MainActor
    func stop() {
        guard engine.isRunning else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        if let url = currentURL {
            Self.logger.info("Recording stopped: \(url.path, privacy: .public)")
        }
        currentURL = nil
    }

    @MainActor
    func pause() {
        guard engine.isRunning else { return }
        engine.pause()
    }

    @MainActor
    func resume() throws {
        guard !engine.isRunning, currentURL != nil else { return }
        try engine.start()
    }

    static func makeRecordingURL(prefix: String = "session") throws -> URL {
        let now = Date()
        let dayFormatter = DateFormatter()
        dayFormatter.dateFormat = "yyyy-MM-dd"
        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HHmmss"

        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let folder = documents
            .appendingPathComponent("GuitarPractice")
            .appendingPathComponent("Recordings")
            .appendingPathComponent(dayFormatter.string(from: now))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("\(prefix)-\(timeFormatter.string(from: now)).m4a")
    }
}
