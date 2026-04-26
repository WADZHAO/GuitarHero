import Foundation

nonisolated struct RatingEntry: Hashable, Sendable {
    let rating: BlockRating
    let date: Date
}

/// Engine-friendly view of a skill plus its recent rating history.
/// Built by `SkillRepository.fetchSnapshots(forGuitar:)` and consumed by `RotationEngine`.
nonisolated struct SkillSnapshot: Identifiable, Hashable, Sendable {
    let id: Int64
    let name: String
    let track: Track
    let guitarCompatibility: GuitarCompatibility
    let currentLevel: Int
    let bpmCeiling: Int?
    let priority: Int
    let kind: SkillKind
    let lastPracticedAt: Date?
    /// Most-recent first, up to 6 entries.
    let recentRatings: [RatingEntry]
}
