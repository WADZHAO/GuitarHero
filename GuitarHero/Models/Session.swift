import Foundation
import GRDB

nonisolated enum GuitarUsed: String, DatabaseValueConvertible, Codable, CaseIterable {
    case electric, acoustic
}

nonisolated struct Session: Codable, Identifiable, Hashable {
    var id: Int64?
    var date: Date
    var guitarUsed: GuitarUsed
    var plannedDurationMin: Int
    var actualDurationMin: Int?
    var recordingPath: String?
    var notes: String?

    enum CodingKeys: String, CodingKey {
        case id, date, notes
        case guitarUsed = "guitar_used"
        case plannedDurationMin = "planned_duration_min"
        case actualDurationMin = "actual_duration_min"
        case recordingPath = "recording_path"
    }
}

nonisolated extension Session: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "sessions"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
