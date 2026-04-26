import Foundation
import GRDB

nonisolated struct SongPhrase: Codable, Identifiable, Hashable {
    var id: Int64?
    var songId: Int64
    var orderIndex: Int
    var startTimestamp: Double
    var endTimestamp: Double
    var phraseDescription: String?
    var difficulty: Int?
    var rating: BlockRating?
    var lastPracticedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, difficulty, rating
        case songId = "song_id"
        case orderIndex = "order_index"
        case startTimestamp = "start_timestamp"
        case endTimestamp = "end_timestamp"
        case phraseDescription = "description"
        case lastPracticedAt = "last_practiced_at"
    }
}

nonisolated extension SongPhrase: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "song_phrases"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
