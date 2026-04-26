import Foundation
import GRDB

nonisolated enum TrackFeel: String, DatabaseValueConvertible, Codable, CaseIterable {
    case bluesShuffle = "blues_shuffle"
    case slowBlues = "slow_blues"
    case rock
    case ballad
    case other
}

nonisolated struct BackingTrack: Codable, Identifiable, Hashable {
    var id: Int64?
    var title: String
    var key: String
    var tempo: Int
    var feel: TrackFeel
    var filePath: String
    var durationSec: Double

    enum CodingKeys: String, CodingKey {
        case id, title, key, tempo, feel
        case filePath = "file_path"
        case durationSec = "duration_sec"
    }
}

nonisolated extension BackingTrack: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "backing_tracks"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
