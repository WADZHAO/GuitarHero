import Foundation
import GRDB

nonisolated enum AlertType: String, DatabaseValueConvertible, Codable, CaseIterable {
    case neglect, plateau
}

nonisolated struct AlertMute: Codable, Identifiable, Hashable {
    var id: Int64?
    var skillId: Int64
    var alertType: AlertType
    var mutedUntil: Date

    enum CodingKeys: String, CodingKey {
        case id
        case skillId = "skill_id"
        case alertType = "alert_type"
        case mutedUntil = "muted_until"
    }
}

nonisolated extension AlertMute: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "alerts_muted"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
