import Foundation
import GRDB

nonisolated struct SkillRepository {
    let writer: any DatabaseWriter

    func fetchAll() async throws -> [Skill] {
        try await writer.read { db in
            try Skill
                .order(Column("track").asc, Column("priority").desc, Column("name").asc)
                .fetchAll(db)
        }
    }

    /// Builds [SkillSnapshot] for the given guitar by joining each eligible skill with its
    /// last 6 session_blocks (ordered most-recent-first).
    func fetchSnapshots(forGuitar guitar: GuitarUsed) async throws -> [SkillSnapshot] {
        try await writer.read { db in
            let skills = try Skill.fetchAll(db).filter { skill in
                Self.compatible(skill.guitarCompatibility, guitar)
            }

            var snapshots: [SkillSnapshot] = []
            snapshots.reserveCapacity(skills.count)
            for skill in skills {
                guard let skillId = skill.id else { continue }
                // Last 6 blocks for this skill, joined to the session for the date.
                let rows = try Row.fetchAll(db, sql: """
                    SELECT b.rating AS rating, s.date AS session_date
                    FROM session_blocks b
                    JOIN sessions s ON s.id = b.session_id
                    WHERE b.skill_id = ? AND b.rating IS NOT NULL
                    ORDER BY s.date DESC, b.id DESC
                    LIMIT 6
                """, arguments: [skillId])
                let ratings: [RatingEntry] = rows.compactMap { row in
                    guard let raw: String = row["rating"],
                          let rating = BlockRating(rawValue: raw),
                          let date: Date = row["session_date"]
                    else { return nil }
                    return RatingEntry(rating: rating, date: date)
                }
                snapshots.append(SkillSnapshot(
                    id: skillId,
                    name: skill.name,
                    track: skill.track,
                    guitarCompatibility: skill.guitarCompatibility,
                    currentLevel: skill.currentLevel,
                    bpmCeiling: skill.bpmCeiling,
                    priority: skill.priority,
                    kind: skill.kind,
                    lastPracticedAt: skill.lastPracticedAt,
                    recentRatings: ratings
                ))
            }
            return snapshots
        }
    }

    func setSelfRating(skillId: Int64, level: Int) async throws {
        try await writer.write { db in
            try db.execute(sql: "UPDATE skills SET current_level = ? WHERE id = ?",
                           arguments: [level, skillId])
        }
    }

    func setBPMCeiling(skillId: Int64, bpm: Int?) async throws {
        try await writer.write { db in
            try db.execute(sql: "UPDATE skills SET bpm_ceiling = ? WHERE id = ?",
                           arguments: [bpm, skillId])
        }
    }

    static func compatible(_ skill: GuitarCompatibility, _ guitar: GuitarUsed) -> Bool {
        switch (skill, guitar) {
        case (.both, _): return true
        case (.electric, .electric): return true
        case (.acoustic, .acoustic): return true
        default: return false
        }
    }
}
