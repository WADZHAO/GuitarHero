import Foundation
import GRDB

nonisolated enum SongStatus: String, DatabaseValueConvertible, Codable, CaseIterable {
    case learning, shelved, mastered
}

nonisolated struct Song: Codable, Identifiable, Hashable {
    var id: Int64?
    var title: String
    var artist: String?
    var sourceUrl: String?
    var difficulty: Int?
    var priority: Int
    var status: SongStatus

    enum CodingKeys: String, CodingKey {
        case id, title, artist, difficulty, priority, status
        case sourceUrl = "source_url"
    }
}

nonisolated extension Song: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "songs"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
