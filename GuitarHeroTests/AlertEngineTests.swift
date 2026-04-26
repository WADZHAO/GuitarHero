import Foundation
import Testing
@testable import GuitarHero

struct AlertEngineTests {

    // MARK: - Neglect

    @Test func neverPracticedSkillIsNeglected() {
        let now = Date()
        let s = skill(id: 1, name: "untouched", lastPracticedAt: nil)
        let alerts = AlertEngine.neglected(inputs(skills: [s], blocks: [], now: now))
        #expect(alerts.count == 1)
        #expect(alerts.first?.skillId == 1)
        #expect(alerts.first?.kind == .neglect)
    }

    @Test func recentlyPracticedSkillIsNotNeglected() {
        let now = Date()
        let s = skill(id: 1, name: "fresh", lastPracticedAt: now - 5 * 86_400)
        let alerts = AlertEngine.neglected(inputs(skills: [s], blocks: [], now: now))
        #expect(alerts.isEmpty)
    }

    @Test func skillPracticedExactlyAtThresholdIsNotYetNeglected() {
        let now = Date()
        let s = skill(id: 1, name: "borderline", lastPracticedAt: now - 9 * 86_400)
        let alerts = AlertEngine.neglected(inputs(skills: [s], blocks: [], now: now))
        #expect(alerts.isEmpty)
    }

    @Test func skillBeyondThresholdIsNeglected() {
        let now = Date()
        let s = skill(id: 1, name: "stale", lastPracticedAt: now - 12 * 86_400)
        let alerts = AlertEngine.neglected(inputs(skills: [s], blocks: [], now: now))
        #expect(alerts.count == 1)
    }

    @Test func mutedNeglectAlertIsSuppressed() {
        let now = Date()
        let s = skill(id: 1, name: "muted", lastPracticedAt: now - 20 * 86_400)
        let muted: [Int64: [AlertType: Date]] = [1: [.neglect: now + 7 * 86_400]]
        let alerts = AlertEngine.neglected(inputs(skills: [s], blocks: [], muted: muted, now: now))
        #expect(alerts.isEmpty)
    }

    @Test func expiredMuteDoesNotSuppress() {
        let now = Date()
        let s = skill(id: 1, name: "muted", lastPracticedAt: now - 20 * 86_400)
        let muted: [Int64: [AlertType: Date]] = [1: [.neglect: now - 1 * 86_400]]
        let alerts = AlertEngine.neglected(inputs(skills: [s], blocks: [], muted: muted, now: now))
        #expect(alerts.count == 1)
    }

    @Test func pseudoSkillsAreNotNeglected() {
        let now = Date()
        let pseudo = skill(id: 1, name: "Improvisation: blues", kind: .pseudo, lastPracticedAt: nil)
        let alerts = AlertEngine.neglected(inputs(skills: [pseudo], blocks: [], now: now))
        #expect(alerts.isEmpty)
    }

    // MARK: - Plateau

    @Test func plateauRequiresGlobalPracticeFloor() {
        // Skill plateaus, but the global gate (≥8 blocks/14d) isn't met.
        let now = Date()
        let s = skill(id: 1, name: "alone", lastPracticedAt: now - 1 * 86_400)
        let blocks = (1...4).map { i in
            RatedSkillBlock(skillId: 1, rating: .shaky, date: now - Double(i) * 86_400)
        }
        let alerts = AlertEngine.plateaued(inputs(skills: [s], blocks: blocks, now: now))
        #expect(alerts.isEmpty)
    }

    @Test func plateauFiresWhenAllConditionsMet() {
        // 4 blocks for skill 1 over 14 days, recent ≤ earlier, plus enough other blocks for global gate.
        let now = Date()
        let s = skill(id: 1, name: "stuck", lastPracticedAt: now - 1 * 86_400)
        let other = skill(id: 2, name: "other", lastPracticedAt: now - 1 * 86_400)
        // skill 1: blocks (oldest -> newest): nailed, nailed, shaky, shaky → recent avg < earlier avg
        let s1Blocks = [
            RatedSkillBlock(skillId: 1, rating: .nailedIt, date: now - 12 * 86_400),
            RatedSkillBlock(skillId: 1, rating: .nailedIt, date: now - 10 * 86_400),
            RatedSkillBlock(skillId: 1, rating: .shaky,    date: now - 4  * 86_400),
            RatedSkillBlock(skillId: 1, rating: .shaky,    date: now - 1  * 86_400),
        ]
        // 4 more blocks for skill 2 to satisfy the global gate (8 total).
        let s2Blocks = (0..<4).map { i in
            RatedSkillBlock(skillId: 2, rating: .shaky, date: now - Double(i) * 86_400)
        }
        let alerts = AlertEngine.plateaued(inputs(skills: [s, other], blocks: s1Blocks + s2Blocks, now: now))
        #expect(alerts.contains { $0.skillId == 1 })
    }

    @Test func plateauDoesNotFireWhenRecentImprovedOverEarlier() {
        let now = Date()
        let s = skill(id: 1, name: "improving", lastPracticedAt: now - 1 * 86_400)
        let s1Blocks = [
            RatedSkillBlock(skillId: 1, rating: .shaky,    date: now - 12 * 86_400),
            RatedSkillBlock(skillId: 1, rating: .shaky,    date: now - 10 * 86_400),
            RatedSkillBlock(skillId: 1, rating: .nailedIt, date: now - 4  * 86_400),
            RatedSkillBlock(skillId: 1, rating: .nailedIt, date: now - 1  * 86_400),
        ]
        let filler = (0..<4).map { i in
            RatedSkillBlock(skillId: 99, rating: .shaky, date: now - Double(i) * 86_400)
        }
        let alerts = AlertEngine.plateaued(inputs(skills: [s], blocks: s1Blocks + filler, now: now))
        #expect(alerts.isEmpty)
    }

    @Test func plateauNeedsAtLeastFourBlocksForSkill() {
        let now = Date()
        let s = skill(id: 1, name: "only-three", lastPracticedAt: now - 1 * 86_400)
        let s1Blocks = [
            RatedSkillBlock(skillId: 1, rating: .shaky,    date: now - 8 * 86_400),
            RatedSkillBlock(skillId: 1, rating: .shaky,    date: now - 4 * 86_400),
            RatedSkillBlock(skillId: 1, rating: .shaky,    date: now - 1 * 86_400),
        ]
        let filler = (0..<8).map { i in
            RatedSkillBlock(skillId: 99, rating: .shaky, date: now - Double(i) * 86_400)
        }
        let alerts = AlertEngine.plateaued(inputs(skills: [s], blocks: s1Blocks + filler, now: now))
        #expect(alerts.isEmpty)
    }

    @Test func mutedPlateauAlertIsSuppressed() {
        let now = Date()
        let s = skill(id: 1, name: "muted", lastPracticedAt: now - 1 * 86_400)
        let blocks = (1...4).map { i in
            RatedSkillBlock(skillId: 1, rating: .shaky, date: now - Double(i) * 86_400)
        }
        let filler = (5..<9).map { i in
            RatedSkillBlock(skillId: 99, rating: .shaky, date: now - Double(i) * 86_400)
        }
        let muted: [Int64: [AlertType: Date]] = [1: [.plateau: now + 7 * 86_400]]
        let alerts = AlertEngine.plateaued(inputs(skills: [s], blocks: blocks + filler, muted: muted, now: now))
        #expect(alerts.isEmpty)
    }

    // MARK: - Helpers

    private func skill(
        id: Int64, name: String,
        kind: SkillKind = .real,
        lastPracticedAt: Date? = nil
    ) -> Skill {
        Skill(
            id: id, name: name, track: .technique,
            guitarCompatibility: .both, currentLevel: 1,
            bpmCeiling: 80, priority: 3, kind: kind,
            lastPracticedAt: lastPracticedAt, createdAt: Date()
        )
    }

    private func inputs(
        skills: [Skill],
        blocks: [RatedSkillBlock],
        muted: [Int64: [AlertType: Date]] = [:],
        now: Date
    ) -> AlertEngine.Inputs {
        AlertEngine.Inputs(skills: skills, recentBlocks: blocks, mutedUntil: muted, now: now)
    }
}
