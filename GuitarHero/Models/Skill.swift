import Foundation
import GRDB

nonisolated enum Track: String, DatabaseValueConvertible, Codable, CaseIterable {
    case technique
    case vocabulary
    case songStudy = "song_study"
    case improvisation
}

nonisolated enum GuitarCompatibility: String, DatabaseValueConvertible, Codable, CaseIterable {
    case electric
    case acoustic
    case both
}

nonisolated enum SkillKind: String, DatabaseValueConvertible, Codable, CaseIterable {
    case real
    case pseudo
}

nonisolated struct Skill: Codable, Identifiable, Hashable {
    var id: Int64?
    var name: String
    var track: Track
    var guitarCompatibility: GuitarCompatibility
    var currentLevel: Int
    var bpmCeiling: Int?
    var priority: Int
    var kind: SkillKind
    var lastPracticedAt: Date?
    var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case track
        case guitarCompatibility = "guitar_compatibility"
        case currentLevel = "current_level"
        case bpmCeiling = "bpm_ceiling"
        case priority
        case kind
        case lastPracticedAt = "last_practiced_at"
        case createdAt = "created_at"
    }
}

nonisolated extension Skill: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "skills"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
