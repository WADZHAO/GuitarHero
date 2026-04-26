import Foundation

/// Engine-friendly view of a phrase + its parent song's metadata.
/// Built by `SongRepository.fetchPlannablePhrases(...)` and consumed by `RotationEngine`.
nonisolated struct PhraseSnapshot: Identifiable, Hashable, Sendable {
    let id: Int64
    let songId: Int64
    let songTitle: String
    let songVideoId: String?
    let songPriority: Int
    let songStatus: SongStatus
    let startSec: Double
    let endSec: Double
    let description: String?
    let lastPracticedAt: Date?
    /// Single most recent rating from `song_phrases.rating`. M4's planner treats this
    /// as the recent_rating_avg directly (phrases don't accumulate per-attempt history yet).
    let latestRating: BlockRating?
}
