import Foundation
import GRDB

nonisolated struct AlertRepository {
    let writer: any DatabaseWriter

    func mutedUntil() async throws -> [Int64: [AlertType: Date]] {
        try await writer.read { db in
            let rows = try AlertMute.fetchAll(db)
            var dict: [Int64: [AlertType: Date]] = [:]
            for row in rows {
                dict[row.skillId, default: [:]][row.alertType] = row.mutedUntil
            }
            return dict
        }
    }

    func mute(skillId: Int64, kind: AlertType, until: Date) async throws {
        try await writer.write { db in
            try db.execute(sql: """
                DELETE FROM alerts_muted
                WHERE skill_id = ? AND alert_type = ?
            """, arguments: [skillId, kind.rawValue])
            var row = AlertMute(id: nil, skillId: skillId, alertType: kind, mutedUntil: until)
            try row.insert(db)
        }
    }
}

extension SessionRepository {
    /// Last-N-days skill-rated blocks, joined with sessions for the date.
    /// Used by `AlertEngine.plateaued` and the dashboard.
    func recentSkillRatedBlocks(since date: Date) async throws -> [RatedSkillBlock] {
        try await writer.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT b.skill_id AS skill_id, b.rating AS rating, s.date AS d
                FROM session_blocks b
                JOIN sessions s ON s.id = b.session_id
                WHERE b.skill_id IS NOT NULL
                  AND b.rating IS NOT NULL
                  AND s.date >= ?
                ORDER BY s.date ASC
            """, arguments: [date])
            return rows.compactMap { r -> RatedSkillBlock? in
                guard let sid: Int64 = r["skill_id"],
                      let raw: String = r["rating"],
                      let rating = BlockRating(rawValue: raw),
                      let when: Date = r["d"]
                else { return nil }
                return RatedSkillBlock(skillId: sid, rating: rating, date: when)
            }
        }
    }
}
