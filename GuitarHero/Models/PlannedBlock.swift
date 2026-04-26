import Foundation

nonisolated enum BlockTarget: Hashable, Sendable {
    case skill(skillId: Int64, name: String, bpmCeiling: Int?)
    case phrase(
        phraseId: Int64,
        songId: Int64,
        songTitle: String,
        videoId: String?,
        startSec: Double,
        endSec: Double,
        description: String?
    )
    case improvisation(pseudoSkillId: Int64, label: String, feelFilter: TrackFeel?)
}

nonisolated struct PlannedBlock: Identifiable, Hashable, Sendable {
    enum Kind: String, Sendable, Hashable {
        case regular
        case push
        case win
    }

    let id: UUID
    let kind: Kind
    let track: Track
    let target: BlockTarget
    let targetMinutes: Int
    /// nil means no metronome.
    let targetBPM: Int?

    init(
        id: UUID = UUID(),
        kind: Kind,
        track: Track,
        target: BlockTarget,
        targetMinutes: Int,
        targetBPM: Int?
    ) {
        self.id = id
        self.kind = kind
        self.track = track
        self.target = target
        self.targetMinutes = targetMinutes
        self.targetBPM = targetBPM
    }
}

nonisolated extension PlannedBlock {
    /// Display name suitable for headers / summaries — works for any target kind.
    var displayName: String {
        switch target {
        case .skill(_, let name, _):
            return name
        case .phrase(_, _, let songTitle, _, _, _, let description):
            if let description, !description.isEmpty {
                return "\(songTitle) — \(description)"
            }
            return songTitle
        case .improvisation(_, let label, _):
            return label
        }
    }

    /// The skill_id this block writes against, when applicable.
    var skillId: Int64? {
        switch target {
        case .skill(let id, _, _):           return id
        case .improvisation(let id, _, _):   return id
        case .phrase:                        return nil
        }
    }

    /// The phrase_id this block writes against, when applicable.
    var phraseId: Int64? {
        switch target {
        case .phrase(let id, _, _, _, _, _, _): return id
        case .skill, .improvisation:            return nil
        }
    }
}
