import Foundation
import GRDB

nonisolated enum BlockRating: String, DatabaseValueConvertible, Codable, CaseIterable {
    case nailedIt = "nailed_it"
    case shaky
    case notYet = "not_yet"
}

nonisolated struct SessionBlock: Codable, Identifiable, Hashable {
    var id: Int64?
    var sessionId: Int64?
    var skillId: Int64?
    var phraseId: Int64?
    var durationMin: Int
    var exerciseType: String
    var rating: BlockRating?
    var bpmAchieved: Int?
    var notes: String?
    var startedAtOffsetSec: Double = 0

    enum CodingKeys: String, CodingKey {
        case id, rating, notes
        case sessionId = "session_id"
        case skillId = "skill_id"
        case phraseId = "phrase_id"
        case durationMin = "duration_min"
        case exerciseType = "exercise_type"
        case bpmAchieved = "bpm_achieved"
        case startedAtOffsetSec = "started_at_offset_sec"
    }
}

nonisolated extension SessionBlock: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "session_blocks"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
