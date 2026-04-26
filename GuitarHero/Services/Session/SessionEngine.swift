import Foundation

/// Pure state machine for a practice session. Owns no audio or DB.
/// Emits `SessionEvent`s; a single consumer (the coordinator/view-model) drives side effects.
@MainActor
final class SessionEngine {

    enum State: Sendable {
        case idle
        case running
        case ended
    }

    private(set) var state: State = .idle
    private(set) var sessionId: Int64?
    private(set) var plan: [PlannedBlock] = []
    private(set) var currentBlockIndex: Int = 0
    private(set) var isPaused: Bool = false
    private(set) var results: [BlockResult] = []

    /// Wallclock active time bookkeeping for the current block.
    private var blockResumedAt: Date = .distantPast
    private var blockActiveAccum: TimeInterval = 0

    let events: AsyncStream<SessionEvent>
    private let continuation: AsyncStream<SessionEvent>.Continuation

    init() {
        var c: AsyncStream<SessionEvent>.Continuation!
        self.events = AsyncStream(bufferingPolicy: .unbounded) { c = $0 }
        self.continuation = c
    }

    func start(sessionId: Int64, plan: [PlannedBlock]) {
        guard case .idle = state, !plan.isEmpty else { return }
        self.sessionId = sessionId
        self.plan = plan
        self.currentBlockIndex = 0
        self.results = []
        self.state = .running
        beginCurrentBlock()
        continuation.yield(.sessionStarted(sessionId: sessionId, plan: plan))
        continuation.yield(.blockStarted(plan[0], blockIndex: 0))
    }

    func rateAndAdvance(rating: BlockRating, bpmAchieved: Int? = nil) {
        guard case .running = state, currentBlockIndex < plan.count else { return }
        let active = currentActiveDuration()
        // Recording offset for this block = sum of all prior blocks' active durations.
        // Recorder pauses when engine pauses, so active practice time matches the
        // file's frame position at the moment this block started.
        let priorActiveSum = results.reduce(0.0) { $0 + $1.activeDurationSec }
        let result = BlockResult(
            block: plan[currentBlockIndex],
            rating: rating,
            bpmAchieved: bpmAchieved,
            activeDurationSec: active,
            recordingOffsetSec: priorActiveSum
        )
        results.append(result)
        continuation.yield(.blockEnded(result))

        currentBlockIndex += 1
        if currentBlockIndex >= plan.count {
            finishSession()
        } else {
            beginCurrentBlock()
            continuation.yield(.blockStarted(plan[currentBlockIndex], blockIndex: currentBlockIndex))
        }
    }

    func pause() {
        guard case .running = state, !isPaused else { return }
        blockActiveAccum += Date.now.timeIntervalSince(blockResumedAt)
        isPaused = true
        continuation.yield(.sessionPaused)
    }

    func resume() {
        guard case .running = state, isPaused else { return }
        blockResumedAt = .now
        isPaused = false
        continuation.yield(.sessionResumed)
    }

    /// Ends the session early. Any unrated current block is dropped (not persisted).
    func endSession() {
        guard case .running = state else { return }
        finishSession()
    }

    /// Active practice time spent in the current block (excludes pauses).
    func currentActiveDuration() -> TimeInterval {
        if isPaused { return blockActiveAccum }
        return blockActiveAccum + Date.now.timeIntervalSince(blockResumedAt)
    }

    // MARK: - Private

    private func beginCurrentBlock() {
        blockResumedAt = .now
        blockActiveAccum = 0
        isPaused = false
    }

    private func finishSession() {
        let totalSec = results.reduce(0.0) { $0 + $1.activeDurationSec }
        let mins = max(0, Int((totalSec / 60).rounded()))
        state = .ended
        continuation.yield(.sessionEnded(actualDurationMin: mins))
        continuation.finish()
    }
}
