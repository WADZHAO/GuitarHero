import Foundation
import GRDB

nonisolated struct BackingTrackRepository {
    let writer: any DatabaseWriter

    func fetchAll() async throws -> [BackingTrack] {
        try await writer.read { db in
            try BackingTrack
                .order(Column("feel").asc, Column("key").asc, Column("tempo").asc)
                .fetchAll(db)
        }
    }

    /// Wipe and rebuild the table from a snapshot. Filesystem + manifest are the source
    /// of truth; this table is a cache.
    func replaceAll(_ rows: [BackingTrack]) async throws {
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM backing_tracks")
            for row in rows {
                var copy = row
                try copy.insert(db)
            }
        }
    }
}
