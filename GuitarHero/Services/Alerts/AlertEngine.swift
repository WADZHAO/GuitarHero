import Foundation

nonisolated struct Alert: Identifiable, Hashable, Sendable {
    let id: UUID
    let kind: AlertType
    let skillId: Int64
    let skillName: String
    let lastPracticedAt: Date?

    init(id: UUID = UUID(), kind: AlertType, skillId: Int64, skillName: String, lastPracticedAt: Date?) {
        self.id = id
        self.kind = kind
        self.skillId = skillId
        self.skillName = skillName
        self.lastPracticedAt = lastPracticedAt
    }
}

nonisolated struct RatedSkillBlock: Hashable, Sendable {
    let skillId: Int64
    let rating: BlockRating
    let date: Date
}

/// Pure-function alert detection. All inputs explicit; tests pass synthetic data.
nonisolated enum AlertEngine {

    static let neglectThresholdDays: Double = 10
    static let plateauWindowDays: Double = 14
    static let plateauPerSkillBlockMin = 4
    static let plateauGlobalBlockMin = 8

    struct Inputs: Sendable {
        let skills: [Skill]                               // expected pre-filtered to .real, but engine re-filters
        let recentBlocks: [RatedSkillBlock]               // last 14 days, rating != nil, skill_id != nil
        let mutedUntil: [Int64: [AlertType: Date]]
        let now: Date
    }

    static func neglected(_ inputs: Inputs) -> [Alert] {
        let cutoff = inputs.now.addingTimeInterval(-neglectThresholdDays * 86_400)
        return inputs.skills
            .filter { $0.kind == .real }
            .compactMap { skill -> Alert? in
                guard let id = skill.id else { return nil }
                if let muted = inputs.mutedUntil[id]?[.neglect], muted > inputs.now { return nil }
                let isNeglected: Bool
                if let last = skill.lastPracticedAt {
                    isNeglected = last < cutoff
                } else {
                    isNeglected = true
                }
                guard isNeglected else { return nil }
                return Alert(
                    kind: .neglect, skillId: id,
                    skillName: skill.name, lastPracticedAt: skill.lastPracticedAt
                )
            }
    }

    static func plateaued(_ inputs: Inputs) -> [Alert] {
        // Global gate: don't fire plateau alerts during low-practice windows.
        guard inputs.recentBlocks.count >= plateauGlobalBlockMin else { return [] }

        return inputs.skills
            .filter { $0.kind == .real }
            .compactMap { skill -> Alert? in
                guard let id = skill.id else { return nil }
                if let muted = inputs.mutedUntil[id]?[.plateau], muted > inputs.now { return nil }

                let blocks = inputs.recentBlocks
                    .filter { $0.skillId == id }
                    .sorted { $0.date < $1.date }
                guard blocks.count >= plateauPerSkillBlockMin else { return nil }

                let recent = blocks.suffix(3).map { score($0.rating) }
                let earlier = blocks.dropLast(3).map { score($0.rating) }
                guard !earlier.isEmpty else { return nil }
                let recentAvg = recent.reduce(0, +) / Double(recent.count)
                let earlierAvg = earlier.reduce(0, +) / Double(earlier.count)
                guard recentAvg <= earlierAvg else { return nil }

                return Alert(
                    kind: .plateau, skillId: id,
                    skillName: skill.name, lastPracticedAt: skill.lastPracticedAt
                )
            }
    }

    private static func score(_ r: BlockRating) -> Double {
        switch r {
        case .nailedIt: return 1.0
        case .shaky:    return 0.5
        case .notYet:   return 0.0
        }
    }
}
