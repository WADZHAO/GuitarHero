import Foundation

nonisolated enum SessionEvent: Sendable {
    case sessionStarted(sessionId: Int64, plan: [PlannedBlock])
    case blockStarted(PlannedBlock, blockIndex: Int)
    case blockEnded(BlockResult)
    case sessionPaused
    case sessionResumed
    case sessionEnded(actualDurationMin: Int)
}
