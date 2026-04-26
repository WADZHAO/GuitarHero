import Combine
import Foundation
import GRDB

/// Data shapes consumed by `ProgressView`. Loaded by `ProgressDashboardViewModel`.

nonisolated struct DayActivity: Identifiable, Hashable, Sendable {
    var id: Date { date }
    let date: Date
    let minutes: Int
}

nonisolated struct BPMPoint: Identifiable, Hashable, Sendable {
    let id: UUID
    let date: Date
    let bpm: Int

    init(id: UUID = UUID(), date: Date, bpm: Int) {
        self.id = id
        self.date = date
        self.bpm = bpm
    }
}

nonisolated struct RatingCount: Identifiable, Hashable, Sendable {
    var id: String { rating.rawValue }
    let rating: BlockRating
    let count: Int
}

nonisolated struct SkillActivityRow: Identifiable, Hashable, Sendable {
    let id: Int64
    let name: String
    let track: Track
    let lastPracticedAt: Date?
    let bpmCeiling: Int?
    /// Most-recent first.
    let recentRatings: [BlockRating]
}

@MainActor
final class ProgressDashboardViewModel: ObservableObject {
    @Published private(set) var calendar: [DayActivity] = []
    @Published private(set) var ratingCounts: [RatingCount] = []
    @Published private(set) var skillActivity: [SkillActivityRow] = []
    @Published private(set) var bpmSkills: [Skill] = []
    @Published var selectedBPMSkillId: Int64?
    @Published private(set) var bpmHistory: [BPMPoint] = []
    @Published private(set) var error: String?

    private let db: AppDatabase

    init(db: AppDatabase) {
        self.db = db
    }

    func load() async {
        let now = Date()
        let calendarStart = now.addingTimeInterval(-84 * 86_400)
        let ratingStart = now.addingTimeInterval(-30 * 86_400)
        do {
            async let cal = loadCalendar(since: calendarStart)
            async let counts = loadRatingCounts(since: ratingStart)
            async let activity = loadSkillActivity()
            async let bpmCandidates = loadBPMSkills()

            self.calendar = try await cal
            self.ratingCounts = try await counts
            self.skillActivity = try await activity
            self.bpmSkills = try await bpmCandidates
            if selectedBPMSkillId == nil {
                selectedBPMSkillId = bpmSkills.first?.id
            }
            await loadSelectedBPMHistory()
        } catch {
            self.error = "Couldn't load progress: \(error.localizedDescription)"
        }
    }

    func loadSelectedBPMHistory() async {
        guard let id = selectedBPMSkillId else { bpmHistory = []; return }
        do { bpmHistory = try await loadBPMHistory(skillId: id) }
        catch { bpmHistory = [] }
    }

    // MARK: - Queries

    private func loadCalendar(since: Date) async throws -> [DayActivity] {
        try await db.writer.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT date AS d, actual_duration_min AS mins
                FROM sessions
                WHERE date >= ? AND actual_duration_min IS NOT NULL
            """, arguments: [since])
            var byDay: [Date: Int] = [:]
            let cal = Calendar.current
            for row in rows {
                guard let date: Date = row["d"], let mins: Int = row["mins"] else { continue }
                let day = cal.startOfDay(for: date)
                byDay[day, default: 0] += mins
            }
            return byDay.map { DayActivity(date: $0.key, minutes: $0.value) }
                        .sorted { $0.date < $1.date }
        }
    }

    private func loadRatingCounts(since: Date) async throws -> [RatingCount] {
        try await db.writer.read { db in
            // Real-skill blocks only (filter via join + kind), last 30 days.
            let rows = try Row.fetchAll(db, sql: """
                SELECT b.rating AS rating, COUNT(*) AS n
                FROM session_blocks b
                JOIN sessions s   ON s.id = b.session_id
                JOIN skills k     ON k.id = b.skill_id
                WHERE b.skill_id IS NOT NULL
                  AND b.rating IS NOT NULL
                  AND k.kind = 'real'
                  AND s.date >= ?
                GROUP BY b.rating
            """, arguments: [since])
            var out: [RatingCount] = []
            for row in rows {
                guard let raw: String = row["rating"],
                      let r = BlockRating(rawValue: raw),
                      let n: Int = row["n"]
                else { continue }
                out.append(RatingCount(rating: r, count: n))
            }
            return out
        }
    }

    private func loadSkillActivity() async throws -> [SkillActivityRow] {
        let repo = SkillRepository(writer: db.writer)
        // Reuse fetchSnapshots for "both" guitar to get all skills + recent ratings.
        // Real skills only.
        let bothSnapshots = try await repo.fetchSnapshots(forGuitar: .electric)
        let acousticSnapshots = try await repo.fetchSnapshots(forGuitar: .acoustic)
        // Merge by id, prefer the first occurrence; this captures the union of compatible skills.
        var byID: [Int64: SkillSnapshot] = [:]
        for s in bothSnapshots + acousticSnapshots where s.kind == .real {
            byID[s.id] = s
        }
        return byID.values
            .sorted { ($0.lastPracticedAt ?? .distantPast) > ($1.lastPracticedAt ?? .distantPast) }
            .map { snap in
                SkillActivityRow(
                    id: snap.id, name: snap.name, track: snap.track,
                    lastPracticedAt: snap.lastPracticedAt,
                    bpmCeiling: snap.bpmCeiling,
                    recentRatings: snap.recentRatings.map(\.rating)
                )
            }
    }

    private func loadBPMSkills() async throws -> [Skill] {
        try await db.writer.read { db in
            try Skill
                .filter(Column("kind") == "real")
                .filter(Column("bpm_ceiling") != nil)
                .order(Column("name").asc)
                .fetchAll(db)
        }
    }

    private func loadBPMHistory(skillId: Int64) async throws -> [BPMPoint] {
        try await db.writer.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT s.date AS d, b.bpm_achieved AS bpm
                FROM session_blocks b
                JOIN sessions s ON s.id = b.session_id
                WHERE b.skill_id = ? AND b.bpm_achieved IS NOT NULL
                ORDER BY s.date ASC
            """, arguments: [skillId])
            return rows.compactMap { r in
                guard let date: Date = r["d"], let bpm: Int = r["bpm"] else { return nil }
                return BPMPoint(date: date, bpm: bpm)
            }
        }
    }
}
