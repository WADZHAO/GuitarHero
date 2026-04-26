import Foundation
import Testing
@testable import GuitarHero

struct RotationEngineTests {

    // MARK: - Cold-start

    @Test func coldStartProducesPlanFromHighestPrioritySkills() {
        let now = Date()
        let skills: [SkillSnapshot] = [
            seed(id: 1, name: "Chromatic warmup", track: .technique, bpm: 80, priority: 4),
            seed(id: 2, name: "Pentatonic box 1", track: .technique, bpm: 90, priority: 4),
            seed(id: 3, name: "String skipping",  track: .technique, bpm: 80, priority: 2),
            seed(id: 4, name: "Blues box 1 licks", track: .vocabulary, bpm: nil, priority: 4),
        ]

        let plan = RotationEngine.plan(
            skills: skills, durationMin: 30, guitar: .electric, now: now
        )

        #expect(plan.count >= 2 && plan.count <= 5)
        // No push or win possible day-one (no rating history).
        #expect(plan.allSatisfy { $0.kind == .regular })
        // Track balance: a 30-min plan with both technique and vocabulary should include both.
        let tracks = Set(plan.map(\.track))
        #expect(tracks.contains(.technique))
        #expect(tracks.contains(.vocabulary))
    }

    @Test func coldStartScoresPriorityOverEqualOthers() {
        let now = Date()
        let high = seed(id: 1, name: "high-prio", track: .technique, bpm: 80, priority: 5)
        let low  = seed(id: 2, name: "low-prio",  track: .technique, bpm: 80, priority: 1)
        #expect(RotationEngine.score(high, now: now) > RotationEngine.score(low, now: now))
    }

    @Test func neverPracticedHasMaxStaleness() {
        let now = Date()
        let s = seed(id: 1, name: "never", track: .technique, bpm: 80, priority: 3,
                     lastPracticedAt: nil, ratings: [])
        // Score = 1.0 × 3 × (1 − 0.5) = 1.5
        #expect(abs(RotationEngine.score(s, now: now) - 1.5) < 1e-9)
    }

    // MARK: - Push selection

    @Test func pushPicksTechniqueWithMostRecentNailedIt() {
        let now = Date()
        let candidate = seed(
            id: 1, name: "ready-for-push", track: .technique, bpm: 90, priority: 3,
            ratings: [(.nailedIt, now), (.nailedIt, now - 86_400), (.shaky, now - 2 * 86_400)]
        )
        let stalled = seed(
            id: 2, name: "stalling", track: .technique, bpm: 90, priority: 3,
            ratings: [(.notYet, now), (.shaky, now - 86_400), (.shaky, now - 2 * 86_400)]
        )
        let novel = seed(
            id: 3, name: "no-history", track: .technique, bpm: 90, priority: 3, ratings: []
        )

        let push = RotationEngine.pickPush(from: [candidate, stalled, novel])
        #expect(push?.id == 1)
    }

    @Test func pushIsNilWhenNoQualifyingSkill() {
        let now = Date()
        let none = [
            seed(id: 1, name: "no-bpm", track: .vocabulary, bpm: nil, priority: 4,
                 ratings: [(.nailedIt, now)]),
            seed(id: 2, name: "stalling", track: .technique, bpm: 80, priority: 3,
                 ratings: [(.notYet, now)]),
        ]
        #expect(RotationEngine.pickPush(from: none) == nil)
    }

    @Test func pushBpmIsBumpedFivePercentInPlan() {
        let now = Date()
        let s = seed(
            id: 1, name: "boost-me", track: .technique, bpm: 100, priority: 3,
            ratings: [(.nailedIt, now), (.nailedIt, now - 86_400)]
        )
        let plan = RotationEngine.plan(skills: [s], durationMin: 20, guitar: .electric, now: now)
        let pushBlock = plan.first { $0.kind == .push }
        #expect(pushBlock != nil)
        // ceil(100 * 1.05) = 105
        #expect(pushBlock?.targetBPM == 105)
    }

    // MARK: - Win selection

    @Test func winPicksMostRecentNailedItAcrossSkills() {
        let recent = Date()
        let older = recent - 5 * 86_400
        let a = seed(id: 1, name: "older-win", track: .technique, bpm: 80, priority: 3,
                     ratings: [(.nailedIt, older)])
        let b = seed(id: 2, name: "newer-win", track: .technique, bpm: 80, priority: 3,
                     ratings: [(.nailedIt, recent)])
        let win = RotationEngine.pickWin(from: [a, b])
        #expect(win?.id == 2)
    }

    @Test func winIsNilWhenNoRecentNailedIt() {
        let now = Date()
        let s = seed(id: 1, name: "no-nail", track: .technique, bpm: 80, priority: 3,
                     ratings: [(.shaky, now), (.notYet, now - 86_400)])
        #expect(RotationEngine.pickWin(from: [s]) == nil)
    }

    // MARK: - Eligibility

    @Test func acousticOnlySkillsExcludedFromElectricSession() {
        let now = Date()
        let acoustic = seed(id: 1, name: "Travis", track: .technique, bpm: 70, priority: 3,
                            compatibility: .acoustic)
        let plan = RotationEngine.plan(
            skills: [acoustic], durationMin: 20, guitar: .electric, now: now
        )
        #expect(plan.isEmpty)
    }

    @Test func bothCompatibleSkillsAreEligibleEither() {
        let now = Date()
        let any = seed(id: 1, name: "Chromatic", track: .technique, bpm: 80, priority: 3,
                       compatibility: .both)
        let elec = RotationEngine.plan(skills: [any], durationMin: 20, guitar: .electric, now: now)
        let acou = RotationEngine.plan(skills: [any], durationMin: 20, guitar: .acoustic, now: now)
        #expect(!elec.isEmpty)
        #expect(!acou.isEmpty)
    }

    // MARK: - Ordering

    @Test func winBlockIsLastWhenPresent() {
        let now = Date()
        let pushable = seed(id: 1, name: "push-able", track: .technique, bpm: 100, priority: 4,
                            ratings: [(.nailedIt, now), (.nailedIt, now - 86_400)])
        let winable = seed(id: 2, name: "win-able", track: .vocabulary, bpm: nil, priority: 3,
                           ratings: [(.nailedIt, now)])
        let regular = seed(id: 3, name: "regular", track: .technique, bpm: 80, priority: 2)

        let plan = RotationEngine.plan(
            skills: [pushable, winable, regular],
            durationMin: 45, guitar: .electric, now: now
        )
        #expect(plan.last?.kind == .win)
    }

    // MARK: - Phrase plannability (M4)

    @Test func phraseAppearsInPlanWhenSongIsLearning() {
        let now = Date()
        let s = seed(id: 1, name: "regular skill", track: .technique, bpm: 80, priority: 1)
        let p = phrase(id: 10, songId: 100, status: .learning, songPriority: 5)
        let plan = RotationEngine.plan(
            skills: [s], phrases: [p],
            durationMin: 30, guitar: .electric, now: now
        )
        // Phrase has higher score (priority 5 vs 1) so it should be selected.
        let phraseBlocks = plan.filter { if case .phrase = $0.target { return true } else { return false } }
        #expect(!phraseBlocks.isEmpty)
    }

    @Test func phraseFromShelvedSongIsExcluded() {
        let now = Date()
        let s = seed(id: 1, name: "skill", track: .technique, bpm: 80, priority: 3)
        let shelved = phrase(id: 10, songId: 100, status: .shelved, songPriority: 5)
        let plan = RotationEngine.plan(
            skills: [s], phrases: [shelved],
            durationMin: 30, guitar: .electric, now: now
        )
        let phraseBlocks = plan.filter { if case .phrase = $0.target { return true } else { return false } }
        #expect(phraseBlocks.isEmpty)
    }

    @Test func phraseCapLimitsToTwoPerSong() {
        let now = Date()
        let phrases = (1...5).map { i in
            phrase(id: Int64(i), songId: 100, status: .learning, songPriority: 5,
                   description: "phrase \(i)")
        }
        let plan = RotationEngine.plan(
            skills: [], phrases: phrases,
            durationMin: 60, guitar: .electric, now: now
        )
        let phraseBlocks = plan.filter { if case .phrase = $0.target { return true } else { return false } }
        #expect(phraseBlocks.count <= 2)
    }

    @Test func phraseCapAllowsMultiplePhrasesAcrossDifferentSongs() {
        let now = Date()
        let song1Phrases = (1...3).map { i in
            phrase(id: Int64(i), songId: 1, status: .learning, songPriority: 4)
        }
        let song2Phrases = (4...6).map { i in
            phrase(id: Int64(i), songId: 2, status: .learning, songPriority: 4)
        }
        let plan = RotationEngine.plan(
            skills: [], phrases: song1Phrases + song2Phrases,
            durationMin: 60, guitar: .electric, now: now
        )
        let song1Count = plan.filter {
            if case .phrase(_, let songId, _, _, _, _, _) = $0.target { return songId == 1 }
            return false
        }.count
        let song2Count = plan.filter {
            if case .phrase(_, let songId, _, _, _, _, _) = $0.target { return songId == 2 }
            return false
        }.count
        #expect(song1Count <= 2)
        #expect(song2Count <= 2)
    }

    @Test func phraseCanBeAWinWhenRecentlyNailed() {
        let now = Date()
        let p = phrase(id: 10, songId: 100, status: .learning, songPriority: 3,
                       latestRating: .nailedIt, lastPracticedAt: now - 2 * 86_400)
        let candidate = RotationEngine.pickWinCandidate(skills: [], phrases: [p])
        guard case .phrase(let picked)? = candidate else { Issue.record("expected phrase win"); return }
        #expect(picked.id == 10)
    }

    // MARK: - Pseudo-skill plannability (M4)

    @Test func pseudoSkillProducesImprovisationBlock() {
        let now = Date()
        let pseudo = seed(
            id: 1, name: "Improvisation: blues", track: .improvisation,
            bpm: nil, priority: 5, kind: .pseudo
        )
        let plan = RotationEngine.plan(
            skills: [pseudo], phrases: [],
            durationMin: 20, guitar: .electric, now: now
        )
        let improv = plan.first {
            if case .improvisation = $0.target { return true } else { return false }
        }
        #expect(improv != nil)
    }

    @Test func pseudoSkillNamedBluesGetsBluesShuffleFilter() {
        let pseudo = seed(
            id: 1, name: "Improvisation: blues", track: .improvisation,
            bpm: nil, priority: 3, kind: .pseudo
        )
        let plan = RotationEngine.plan(
            skills: [pseudo], phrases: [],
            durationMin: 20, guitar: .electric, now: Date()
        )
        guard let target = plan.first?.target,
              case .improvisation(_, _, let feel) = target
        else { Issue.record("expected improvisation block"); return }
        #expect(feel == .bluesShuffle)
    }

    @Test func pushSkipsPseudoSkillsEvenIfTheyHaveNailedIt() {
        let now = Date()
        // Pseudo-skill with .nailedIt history — push must NOT pick it (no real BPM ceiling, not real skill).
        let pseudo = seed(
            id: 1, name: "Improvisation: rock", track: .improvisation,
            bpm: nil, priority: 3, kind: .pseudo,
            ratings: [(.nailedIt, now), (.nailedIt, now - 86_400)]
        )
        // pushPool inside plan() filters to .real, so pickPush sees no candidates.
        // Indirect test: build the plan and ensure no .push block exists.
        let plan = RotationEngine.plan(
            skills: [pseudo], phrases: [],
            durationMin: 30, guitar: .electric, now: now
        )
        #expect(plan.allSatisfy { $0.kind != .push })
    }

    // MARK: - Helpers

    private func phrase(
        id: Int64,
        songId: Int64,
        status: SongStatus = .learning,
        songPriority: Int = 3,
        description: String? = nil,
        latestRating: BlockRating? = nil,
        lastPracticedAt: Date? = nil
    ) -> PhraseSnapshot {
        PhraseSnapshot(
            id: id,
            songId: songId,
            songTitle: "Song \(songId)",
            songVideoId: nil,
            songPriority: songPriority,
            songStatus: status,
            startSec: 0, endSec: 30,
            description: description,
            lastPracticedAt: lastPracticedAt,
            latestRating: latestRating
        )
    }

    private func seed(
        id: Int64,
        name: String,
        track: Track,
        bpm: Int?,
        priority: Int,
        compatibility: GuitarCompatibility = .both,
        kind: SkillKind = .real,
        lastPracticedAt: Date? = nil,
        ratings: [(BlockRating, Date)] = []
    ) -> SkillSnapshot {
        SkillSnapshot(
            id: id,
            name: name,
            track: track,
            guitarCompatibility: compatibility,
            currentLevel: 1,
            bpmCeiling: bpm,
            priority: priority,
            kind: kind,
            lastPracticedAt: lastPracticedAt,
            recentRatings: ratings.map { RatingEntry(rating: $0.0, date: $0.1) }
        )
    }
}
