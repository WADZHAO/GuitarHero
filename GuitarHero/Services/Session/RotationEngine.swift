import Foundation

/// Pure-function planner. Inputs: snapshots of eligible skills + phrases + duration + guitar.
/// Output: an ordered list of `PlannedBlock`s.
///
/// Score formula (same for all candidates):
///   staleness × priority × (1 − recent_rating_avg)
/// where
///   staleness         = clamp(daysSinceLastPracticed / 14, 0, 1); 1.0 if never practiced.
///   recent_rating_avg = mean of last 6 ratings (nailed=1, shaky=0.5, notYet=0); 0.5 if no ratings.
///
/// Phrases use `song.priority` for `priority` and treat `song_phrases.rating` as the
/// single recent rating (no per-attempt history yet).
///
/// Push: a real technique skill the user is already competent at, played at +5% of BPM ceiling.
/// Win:  a real skill or phrase nailed within the last 3 ratings.
/// Regular fills the rest, with track balance and a per-song phrase cap of 2.
nonisolated enum RotationEngine {

    static let phraseCapPerSong = 2

    static func plan(
        skills: [SkillSnapshot],
        phrases: [PhraseSnapshot] = [],
        durationMin: Int,
        guitar: GuitarUsed,
        now: Date
    ) -> [PlannedBlock] {
        let eligibleSkills = skills.filter { compatible($0, guitar) }
        let eligiblePhrases = phrases.filter { $0.songStatus == .learning }
        guard durationMin > 0,
              !(eligibleSkills.isEmpty && eligiblePhrases.isEmpty)
        else { return [] }

        let numBlocks = clamp(Int((Double(durationMin) / 10.0).rounded()), low: 2, high: 5)
        let perBlockMin = max(1, durationMin / numBlocks)

        var picks: [PlannedBlock] = []
        var usedSkillIDs: Set<Int64> = []
        var usedPhraseIDs: Set<Int64> = []
        var phrasesPerSong: [Int64: Int] = [:]

        // Push: real technique skills only.
        let pushPool = eligibleSkills.filter { $0.kind == .real }
        if let push = pickPush(from: pushPool) {
            picks.append(skillBlock(push, kind: .push, perBlockMin: perBlockMin, isPush: true))
            usedSkillIDs.insert(push.id)
        }

        // Win: a real skill or a phrase recently nailed.
        let winSkillPool = eligibleSkills.filter { $0.kind == .real && !usedSkillIDs.contains($0.id) }
        if let win = pickWinCandidate(skills: winSkillPool, phrases: eligiblePhrases) {
            switch win {
            case .skill(let s):
                picks.append(skillBlock(s, kind: .win, perBlockMin: perBlockMin, isPush: false))
                usedSkillIDs.insert(s.id)
            case .phrase(let p):
                picks.append(phraseBlock(p, kind: .win, perBlockMin: perBlockMin))
                usedPhraseIDs.insert(p.id)
                phrasesPerSong[p.songId, default: 0] += 1
            }
        }

        // Regular slots: score everything together, sort, two-pass select.
        let regularSlots = numBlocks - picks.count
        if regularSlots > 0 {
            var scored: [(Candidate, Double)] = []
            for s in eligibleSkills where !usedSkillIDs.contains(s.id) {
                scored.append((.skill(s), score(s, now: now)))
            }
            for p in eligiblePhrases where !usedPhraseIDs.contains(p.id) {
                scored.append((.phrase(p), score(p, now: now)))
            }
            scored.sort { $0.1 > $1.1 }

            var picked: [Candidate] = []
            var seenTracks: Set<Track> = []

            // Pass 1: prefer one block per track.
            for (c, _) in scored {
                if picked.count >= regularSlots { break }
                if seenTracks.contains(c.track) { continue }
                guard canAdd(c, phrasesPerSong: phrasesPerSong) else { continue }
                picked.append(c)
                seenTracks.insert(c.track)
                if case .phrase(let p) = c { phrasesPerSong[p.songId, default: 0] += 1 }
            }
            // Pass 2: fill remaining strictly by score.
            for (c, _) in scored {
                if picked.count >= regularSlots { break }
                if picked.contains(where: { $0.matches(c) }) { continue }
                guard canAdd(c, phrasesPerSong: phrasesPerSong) else { continue }
                picked.append(c)
                if case .phrase(let p) = c { phrasesPerSong[p.songId, default: 0] += 1 }
            }

            for c in picked {
                switch c {
                case .skill(let s):
                    picks.append(skillBlock(s, kind: .regular, perBlockMin: perBlockMin, isPush: false))
                case .phrase(let p):
                    picks.append(phraseBlock(p, kind: .regular, perBlockMin: perBlockMin))
                }
            }
        }

        return reorder(picks)
    }

    // MARK: - Scoring

    static func score(_ s: SkillSnapshot, now: Date) -> Double {
        let staleness: Double = {
            guard let last = s.lastPracticedAt else { return 1.0 }
            let days = now.timeIntervalSince(last) / 86_400
            return clamp(days / 14, low: 0, high: 1)
        }()
        let recent = s.recentRatings.prefix(6)
        let avg: Double = recent.isEmpty
            ? 0.5
            : recent.map(ratingScore).reduce(0, +) / Double(recent.count)
        return staleness * Double(s.priority) * (1 - avg)
    }

    static func score(_ p: PhraseSnapshot, now: Date) -> Double {
        let staleness: Double = {
            guard let last = p.lastPracticedAt else { return 1.0 }
            let days = now.timeIntervalSince(last) / 86_400
            return clamp(days / 14, low: 0, high: 1)
        }()
        let avg: Double
        if let r = p.latestRating {
            avg = ratingValue(r)
        } else {
            avg = 0.5
        }
        return staleness * Double(p.songPriority) * (1 - avg)
    }

    private static func ratingScore(_ entry: RatingEntry) -> Double {
        ratingValue(entry.rating)
    }

    private static func ratingValue(_ rating: BlockRating) -> Double {
        switch rating {
        case .nailedIt: return 1.0
        case .shaky:    return 0.5
        case .notYet:   return 0.0
        }
    }

    // MARK: - Push / Win

    static func pickPush(from skills: [SkillSnapshot]) -> SkillSnapshot? {
        let candidates = skills.filter { s in
            guard s.bpmCeiling != nil else { return false }
            let last3 = s.recentRatings.prefix(3)
            let last6 = s.recentRatings.prefix(6)
            let stalling = last3.contains { $0.rating == .notYet }
            let competent = last6.contains { $0.rating == .nailedIt }
            return !stalling && competent
        }
        return candidates.max { lhs, rhs in
            let l = lhs.recentRatings.prefix(6).filter { $0.rating == .nailedIt }.count
            let r = rhs.recentRatings.prefix(6).filter { $0.rating == .nailedIt }.count
            return l < r
        }
    }

    enum WinCandidate {
        case skill(SkillSnapshot)
        case phrase(PhraseSnapshot)
    }

    /// Convenience for callers (and existing tests) that only care about skill wins.
    static func pickWin(from skills: [SkillSnapshot]) -> SkillSnapshot? {
        if case .skill(let s) = pickWinCandidate(skills: skills, phrases: []) {
            return s
        }
        return nil
    }

    static func pickWinCandidate(
        skills: [SkillSnapshot],
        phrases: [PhraseSnapshot]
    ) -> WinCandidate? {
        // Skill candidates: most-recent nailed_it within last 3 ratings, sort by date.
        let skillEntries: [(SkillSnapshot, Date)] = skills.compactMap { s in
            guard let entry = s.recentRatings.prefix(3).first(where: { $0.rating == .nailedIt })
            else { return nil }
            return (s, entry.date)
        }
        // Phrase candidates: latestRating == nailed_it.
        let phraseEntries: [(PhraseSnapshot, Date)] = phrases.compactMap { p in
            guard p.latestRating == .nailedIt, let last = p.lastPracticedAt else { return nil }
            return (p, last)
        }

        let skillBest = skillEntries.max { $0.1 < $1.1 }
        let phraseBest = phraseEntries.max { $0.1 < $1.1 }

        switch (skillBest, phraseBest) {
        case (nil, nil): return nil
        case (let s?, nil): return .skill(s.0)
        case (nil, let p?): return .phrase(p.0)
        case (let s?, let p?): return s.1 >= p.1 ? .skill(s.0) : .phrase(p.0)
        }
    }

    // MARK: - Block construction helpers

    private static func skillBlock(
        _ s: SkillSnapshot, kind: PlannedBlock.Kind, perBlockMin: Int, isPush: Bool
    ) -> PlannedBlock {
        let target: BlockTarget
        if s.kind == .pseudo, s.track == .improvisation {
            target = .improvisation(
                pseudoSkillId: s.id,
                label: s.name,
                feelFilter: feelFilter(forImprovisationLabel: s.name)
            )
        } else {
            target = .skill(skillId: s.id, name: s.name, bpmCeiling: s.bpmCeiling)
        }
        let bpm: Int? = {
            guard let ceiling = s.bpmCeiling else { return nil }
            return isPush ? Int(ceil(Double(ceiling) * 1.05)) : ceiling
        }()
        return PlannedBlock(
            kind: kind, track: s.track, target: target,
            targetMinutes: perBlockMin, targetBPM: bpm
        )
    }

    private static func phraseBlock(
        _ p: PhraseSnapshot, kind: PlannedBlock.Kind, perBlockMin: Int
    ) -> PlannedBlock {
        let target: BlockTarget = .phrase(
            phraseId: p.id, songId: p.songId, songTitle: p.songTitle,
            videoId: p.songVideoId, startSec: p.startSec, endSec: p.endSec,
            description: p.description
        )
        return PlannedBlock(
            kind: kind, track: .songStudy, target: target,
            targetMinutes: perBlockMin, targetBPM: nil
        )
    }

    static func feelFilter(forImprovisationLabel label: String) -> TrackFeel? {
        let lower = label.lowercased()
        if lower.contains("blues")  { return .bluesShuffle }
        if lower.contains("rock")   { return .rock }
        if lower.contains("ballad") { return .ballad }
        return nil
    }

    // MARK: - Internal candidate machinery

    fileprivate enum Candidate {
        case skill(SkillSnapshot)
        case phrase(PhraseSnapshot)

        var track: Track {
            switch self {
            case .skill(let s):  return s.track
            case .phrase:        return .songStudy
            }
        }

        func matches(_ other: Candidate) -> Bool {
            switch (self, other) {
            case (.skill(let a), .skill(let b)):   return a.id == b.id
            case (.phrase(let a), .phrase(let b)): return a.id == b.id
            default: return false
            }
        }
    }

    private static func canAdd(_ c: Candidate, phrasesPerSong: [Int64: Int]) -> Bool {
        if case .phrase(let p) = c {
            return (phrasesPerSong[p.songId] ?? 0) < phraseCapPerSong
        }
        return true
    }

    private static func compatible(_ s: SkillSnapshot, _ guitar: GuitarUsed) -> Bool {
        switch (s.guitarCompatibility, guitar) {
        case (.both, _): return true
        case (.electric, .electric): return true
        case (.acoustic, .acoustic): return true
        default: return false
        }
    }

    private static func reorder(_ picks: [PlannedBlock]) -> [PlannedBlock] {
        var regulars = picks.filter { $0.kind == .regular }
        let push = picks.first { $0.kind == .push }
        let win = picks.first { $0.kind == .win }
        var out: [PlannedBlock] = []
        if !regulars.isEmpty { out.append(regulars.removeFirst()) }
        if let push { out.append(push) }
        out.append(contentsOf: regulars)
        if let win { out.append(win) }
        return out
    }
}

@inline(__always)
nonisolated private func clamp<T: Comparable>(_ value: T, low: T, high: T) -> T {
    Swift.min(Swift.max(value, low), high)
}
