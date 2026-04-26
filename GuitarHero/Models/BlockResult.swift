import Foundation

nonisolated struct BlockResult: Hashable, Sendable {
    let block: PlannedBlock
    let rating: BlockRating
    let bpmAchieved: Int?
    let activeDurationSec: Double
    /// Offset (seconds, active practice time only) of this block's start within
    /// the session's continuous `.m4a` recording. Lets the History view jump
    /// directly to a block. Zero for ad-hoc blocks (no parent session recording).
    let recordingOffsetSec: Double
}
