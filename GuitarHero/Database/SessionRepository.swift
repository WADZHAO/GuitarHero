import Foundation
import GRDB

nonisolated struct SessionRepository {
    let writer: any DatabaseWriter

    func createSession(guitar: GuitarUsed, plannedDurationMin: Int, startedAt: Date) async throws -> Int64 {
        try await writer.write { db in
            var session = Session(
                id: nil,
                date: startedAt,
                guitarUsed: guitar,
                plannedDurationMin: plannedDurationMin,
                actualDurationMin: nil,
                recordingPath: nil,
                notes: nil
            )
            try session.insert(db)
            return session.id ?? 0
        }
    }

    /// Persist a rated block and roll forward the skill or phrase stats in one transaction.
    func recordBlock(sessionId: Int64?, result: BlockResult, at date: Date) async throws {
        try await writer.write { db in
            var block = SessionBlock(
                id: nil,
                sessionId: sessionId,
                skillId: result.block.skillId,
                phraseId: result.block.phraseId,
                durationMin: max(1, Int(round(result.activeDurationSec / 60.0))),
                exerciseType: result.block.kind.rawValue,
                rating: result.rating,
                bpmAchieved: result.bpmAchieved,
                notes: nil,
                startedAtOffsetSec: result.recordingOffsetSec
            )
            try block.insert(db)

            if let skillId = result.block.skillId {
                try db.execute(literal: """
                    UPDATE skills
                    SET last_practiced_at = \(date),
                        bpm_ceiling = CASE
                            WHEN \(result.bpmAchieved) IS NOT NULL
                                 AND (bpm_ceiling IS NULL OR \(result.bpmAchieved) > bpm_ceiling)
                            THEN \(result.bpmAchieved)
                            ELSE bpm_ceiling
                        END
                    WHERE id = \(skillId)
                """)
            } else if let phraseId = result.block.phraseId {
                try db.execute(literal: """
                    UPDATE song_phrases
                    SET last_practiced_at = \(date),
                        rating = \(result.rating.rawValue)
                    WHERE id = \(phraseId)
                """)
            }
        }
    }

    /// Deletes a session and its recording file. ON DELETE CASCADE removes all of
    /// the session's `session_blocks`. Recomputes every real skill's
    /// `last_practiced_at` from the surviving block history so dashboards and
    /// alerts reflect the deletion immediately.
    func deleteSession(sessionId: Int64) async throws {
        // Capture the recording path before the row is gone.
        let path: String? = try await writer.read { db in
            try String.fetchOne(
                db,
                sql: "SELECT recording_path FROM sessions WHERE id = ?",
                arguments: [sessionId]
            )
        }
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM sessions WHERE id = ?", arguments: [sessionId])
            // Recompute last_practiced_at for every skill from remaining blocks.
            try db.execute(sql: """
                UPDATE skills SET last_practiced_at = (
                    SELECT MAX(s.date)
                    FROM session_blocks b
                    JOIN sessions s ON s.id = b.session_id
                    WHERE b.skill_id = skills.id
                )
            """)
        }
        if let path {
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    func finalize(sessionId: Int64, actualDurationMin: Int, recordingPath: String?) async throws {
        try await writer.write { db in
            try db.execute(literal: """
                UPDATE sessions
                SET actual_duration_min = \(actualDurationMin),
                    recording_path = \(recordingPath)
                WHERE id = \(sessionId)
            """)
        }
    }
}
