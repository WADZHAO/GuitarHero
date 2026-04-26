import Combine
import Foundation
import os.log

/// Subscribes to `SessionEngine.events` and orchestrates audio + persistence.
/// Exposes UI-facing @Published state for `SessionView` / `SessionSummaryView`.
@MainActor
final class SessionViewModel: ObservableObject {

    enum Phase: Equatable {
        case starting
        case running
        case finished
        case failed(String)
    }

    @Published private(set) var phase: Phase = .starting
    @Published private(set) var totalBlocks: Int
    @Published private(set) var blockIndex: Int = 0
    @Published private(set) var currentBlock: PlannedBlock?
    @Published private(set) var isPaused: Bool = false
    @Published private(set) var results: [BlockResult] = []
    @Published private(set) var recordingURL: URL?
    @Published private(set) var recordingError: String?
    @Published var bpmAchievedForCurrent: Int?
    @Published private(set) var blockActiveSeconds: TimeInterval = 0
    @Published private(set) var backingTracks: [BackingTrack] = []
    @Published private(set) var nowJammingTrack: BackingTrack?

    private let engine = SessionEngine()
    let metronome = Metronome()
    let backingPlayer = BackingTrackPlayer()
    let tuner: TunerService
    private let recorder: RecordingService
    private let sessionRepo: SessionRepository
    private let backingTrackRepo: BackingTrackRepository
    private let plan: [PlannedBlock]
    private let guitar: GuitarUsed
    private let plannedDurationMin: Int

    private var observerTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?

    private static let logger = Logger(subsystem: "com.yiming.GuitarHero", category: "session.vm")

    init(
        plan: [PlannedBlock],
        guitar: GuitarUsed,
        plannedDurationMin: Int,
        inputs: AudioInputService,
        db: AppDatabase
    ) {
        self.plan = plan
        self.guitar = guitar
        self.plannedDurationMin = plannedDurationMin
        self.totalBlocks = plan.count
        self.recorder = RecordingService(inputs: inputs)
        self.tuner = TunerService(inputs: inputs)
        self.sessionRepo = SessionRepository(writer: db.writer)
        self.backingTrackRepo = BackingTrackRepository(writer: db.writer)

        Task { await self.bootstrap() }
    }

    // MARK: - Public actions

    func rate(_ rating: BlockRating) {
        engine.rateAndAdvance(rating: rating, bpmAchieved: bpmAchievedForCurrent)
    }

    func togglePause() {
        isPaused ? engine.resume() : engine.pause()
    }

    func endEarly() {
        tuner.stop()
        engine.endSession()
    }

    func toggleTuner() {
        if tuner.isRunning { tuner.stop() } else { tuner.start() }
    }

    func startJam(with track: BackingTrack) {
        let url = URL(fileURLWithPath: track.filePath)
        do {
            try backingPlayer.play(url: url)
            nowJammingTrack = track
        } catch {
            recordingError = "Backing track playback failed: \(error.localizedDescription)"
        }
    }

    func stopJam() {
        backingPlayer.stop()
        nowJammingTrack = nil
    }

    func availableBackingTracks(forFeel feel: TrackFeel?) -> [BackingTrack] {
        guard let feel else { return backingTracks }
        return backingTracks.filter { $0.feel == feel }
    }

    // MARK: - Bootstrap

    private func bootstrap() async {
        let started = Date()
        // Load backing tracks early in case any improv blocks fire.
        if plan.contains(where: { if case .improvisation = $0.target { return true } else { return false } }) {
            let folder = BackingTracksManifest.defaultFolder()
            let scanned = await BackingTrackLibrary.reconcile(at: folder)
            try? await backingTrackRepo.replaceAll(scanned)
            backingTracks = (try? await backingTrackRepo.fetchAll()) ?? []
        }

        do {
            let id = try await sessionRepo.createSession(
                guitar: guitar,
                plannedDurationMin: plannedDurationMin,
                startedAt: started
            )
            // Mic permission first; without it the engine writes silence.
            let micOK = await RecordingService.requestMicrophoneAuthorization()
            if !micOK {
                recordingError = "Recording disabled — grant Microphone access in System Settings → Privacy & Security."
            } else {
                do {
                    let url = try recorder.start()
                    recordingURL = url
                } catch {
                    recordingError = "Recording disabled: \(String(describing: error))"
                    Self.logger.error("Recording failed: \(String(describing: error), privacy: .public)")
                }
            }

            observerTask = Task { [weak self] in
                await self?.observe()
            }
            engine.start(sessionId: id, plan: plan)
            phase = .running
            startTickTimer()
        } catch {
            phase = .failed("Couldn't start session: \(error.localizedDescription)")
        }
    }

    // MARK: - Event observation

    private func observe() async {
        for await event in engine.events {
            switch event {
            case .sessionStarted:
                break

            case .blockStarted(let block, let idx):
                currentBlock = block
                blockIndex = idx
                bpmAchievedForCurrent = block.targetBPM
                if let bpm = block.targetBPM {
                    metronome.bpm = Double(bpm)
                    metronome.start()
                } else {
                    metronome.stop()
                }

            case .blockEnded(let result):
                results.append(result)
                metronome.stop()
                stopJam()
                Task { await self.persistBlock(result) }

            case .sessionPaused:
                isPaused = true
                metronome.pause()
                backingPlayer.pause()
                recorder.pause()

            case .sessionResumed:
                isPaused = false
                metronome.resume()
                backingPlayer.resume()
                try? recorder.resume()

            case .sessionEnded(let mins):
                metronome.stop()
                stopJam()
                let url = recordingURL
                recorder.stop()
                tickTask?.cancel()
                phase = .finished
                Task { await self.finalize(actualMin: mins, recordingURL: url) }
            }
        }
    }

    // MARK: - Side effects

    private func persistBlock(_ result: BlockResult) async {
        guard let sessionId = engine.sessionId else { return }
        do {
            try await sessionRepo.recordBlock(sessionId: sessionId, result: result, at: Date())
        } catch {
            Self.logger.error("persistBlock failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func finalize(actualMin: Int, recordingURL: URL?) async {
        guard let sessionId = engine.sessionId else { return }
        do {
            try await sessionRepo.finalize(
                sessionId: sessionId,
                actualDurationMin: actualMin,
                recordingPath: recordingURL?.path
            )
        } catch {
            Self.logger.error("finalize failed: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - Tick timer for live block timer display

    private func startTickTimer() {
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self else { break }
                self.blockActiveSeconds = self.engine.currentActiveDuration()
            }
        }
    }

    deinit {
        observerTask?.cancel()
        tickTask?.cancel()
    }
}
