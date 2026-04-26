import Foundation
import Testing
@testable import GuitarHero

@MainActor
struct SessionEngineTests {

    @Test func startWithEmptyPlanIsNoOp() async {
        let engine = SessionEngine()
        engine.start(sessionId: 1, plan: [])
        #expect(engine.state == .idle)
    }

    @Test func startEmitsSessionStartedAndFirstBlockStarted() async {
        let engine = SessionEngine()
        let plan = [block(skillId: 1, name: "warmup")]
        let received = await collect(engine.events, while: {
            engine.start(sessionId: 42, plan: plan)
            engine.endSession()
        })
        // sessionStarted, blockStarted(0), sessionEnded
        #expect(received.count == 3)
        if case .sessionStarted(let id, _) = received[0] { #expect(id == 42) } else { Issue.record() }
        if case .blockStarted(_, let idx) = received[1] { #expect(idx == 0) } else { Issue.record() }
        if case .sessionEnded = received[2] { } else { Issue.record() }
    }

    @Test func rateAndAdvanceMovesThroughPlan() async {
        let engine = SessionEngine()
        let plan = [
            block(skillId: 1, name: "a"),
            block(skillId: 2, name: "b"),
        ]
        let received = await collect(engine.events, while: {
            engine.start(sessionId: 1, plan: plan)
            engine.rateAndAdvance(rating: .nailedIt)
            engine.rateAndAdvance(rating: .shaky)
        })
        // sessionStarted, blockStarted(0), blockEnded(a), blockStarted(1), blockEnded(b), sessionEnded
        #expect(received.count == 6)
        guard case .blockEnded(let r0) = received[2] else { Issue.record(); return }
        #expect(r0.rating == .nailedIt)
        #expect(r0.block.skillId == 1)
        guard case .blockStarted(_, let i1) = received[3] else { Issue.record(); return }
        #expect(i1 == 1)
        guard case .blockEnded(let r1) = received[4] else { Issue.record(); return }
        #expect(r1.rating == .shaky)
        if case .sessionEnded = received[5] {} else { Issue.record() }
        #expect(engine.state == .ended)
    }

    @Test func pauseAndResumeEmitEvents() async {
        let engine = SessionEngine()
        let plan = [block(skillId: 1, name: "a")]
        let received = await collect(engine.events, while: {
            engine.start(sessionId: 1, plan: plan)
            engine.pause()
            engine.resume()
            engine.endSession()
        })
        // sessionStarted, blockStarted, paused, resumed, sessionEnded
        #expect(received.count == 5)
        if case .sessionPaused = received[2] {} else { Issue.record() }
        if case .sessionResumed = received[3] {} else { Issue.record() }
    }

    @Test func pauseWhenNotRunningIsNoOp() async {
        let engine = SessionEngine()
        engine.pause()
        #expect(engine.isPaused == false)
    }

    @Test func endSessionEmitsSessionEndedAsLastEvent() async {
        let engine = SessionEngine()
        let plan = [block(skillId: 1, name: "a"), block(skillId: 2, name: "b")]
        let received = await collect(engine.events, while: {
            engine.start(sessionId: 1, plan: plan)
            engine.endSession()
        })
        guard case .sessionEnded = received.last else { Issue.record(); return }
        #expect(engine.state == .ended)
    }

    // MARK: - Helpers

    private func block(skillId: Int64, name: String) -> PlannedBlock {
        PlannedBlock(
            kind: .regular,
            track: .technique,
            target: .skill(skillId: skillId, name: name, bpmCeiling: nil),
            targetMinutes: 5,
            targetBPM: nil
        )
    }

    private func collect(
        _ stream: AsyncStream<SessionEvent>,
        while body: () async -> Void
    ) async -> [SessionEvent] {
        let task = Task<[SessionEvent], Never> {
            var out: [SessionEvent] = []
            for await event in stream { out.append(event) }
            return out
        }
        await body()
        return await task.value
    }
}

