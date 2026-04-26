import Foundation
import GRDB

nonisolated struct SongRepository {
    let writer: any DatabaseWriter

    // MARK: Songs

    func fetchAll() async throws -> [Song] {
        try await writer.read { db in
            try Song.order(Column("status").asc, Column("title").asc).fetchAll(db)
        }
    }

    func fetch(id: Int64) async throws -> Song? {
        try await writer.read { db in
            try Song.fetchOne(db, key: id)
        }
    }

    @discardableResult
    func insert(title: String, artist: String?, sourceUrl: String?, priority: Int = 3, status: SongStatus = .learning) async throws -> Int64 {
        try await writer.write { db in
            var s = Song(id: nil, title: title, artist: artist, sourceUrl: sourceUrl, difficulty: nil, priority: priority, status: status)
            try s.insert(db)
            return s.id ?? 0
        }
    }

    func updateStatus(songId: Int64, status: SongStatus) async throws {
        try await writer.write { db in
            try db.execute(
                sql: "UPDATE songs SET status = ? WHERE id = ?",
                arguments: [status.rawValue, songId]
            )
        }
    }

    /// Deletes the song; ON DELETE CASCADE on `song_phrases.song_id` clears all phrases.
    /// Any phrase-block rows in `session_blocks` (with `phrase_id` pointing at deleted
    /// phrases) also cascade away.
    func deleteSong(songId: Int64) async throws {
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM songs WHERE id = ?", arguments: [songId])
        }
    }

    /// Snapshots ready for the rotation engine: phrases whose parent song is `.learning`.
    func fetchPlannablePhrases() async throws -> [PhraseSnapshot] {
        try await writer.read { db in
            let songs = try Song
                .filter(Column("status") == SongStatus.learning.rawValue)
                .fetchAll(db)
            let songsByID = Dictionary(uniqueKeysWithValues: songs.compactMap { song -> (Int64, Song)? in
                guard let id = song.id else { return nil }
                return (id, song)
            })
            let songIDs = Array(songsByID.keys)
            guard !songIDs.isEmpty else { return [] }

            let phrases = try SongPhrase
                .filter(songIDs.contains(Column("song_id")))
                .fetchAll(db)

            return phrases.compactMap { p -> PhraseSnapshot? in
                guard let pid = p.id, let song = songsByID[p.songId] else { return nil }
                return PhraseSnapshot(
                    id: pid,
                    songId: p.songId,
                    songTitle: song.title,
                    songVideoId: song.sourceUrl.flatMap(YouTubeURL.extractVideoID(from:)),
                    songPriority: song.priority,
                    songStatus: song.status,
                    startSec: p.startTimestamp,
                    endSec: p.endTimestamp,
                    description: p.phraseDescription,
                    lastPracticedAt: p.lastPracticedAt,
                    latestRating: p.rating
                )
            }
        }
    }

    // MARK: Phrases

    func fetchPhrases(songId: Int64) async throws -> [SongPhrase] {
        try await writer.read { db in
            try SongPhrase
                .filter(Column("song_id") == songId)
                .order(Column("order_index").asc)
                .fetchAll(db)
        }
    }

    @discardableResult
    func appendPhrase(
        songId: Int64,
        startSec: Double,
        endSec: Double,
        description: String?
    ) async throws -> Int64 {
        try await writer.write { db in
            let nextIndex = (try Int.fetchOne(
                db,
                sql: "SELECT COALESCE(MAX(order_index), -1) + 1 FROM song_phrases WHERE song_id = ?",
                arguments: [songId]
            ) ?? 0)
            var p = SongPhrase(
                id: nil,
                songId: songId,
                orderIndex: nextIndex,
                startTimestamp: startSec,
                endTimestamp: endSec,
                phraseDescription: description,
                difficulty: nil,
                rating: nil,
                lastPracticedAt: nil
            )
            try p.insert(db)
            return p.id ?? 0
        }
    }

    func updatePhrase(
        phraseId: Int64,
        rating: BlockRating,
        practicedAt: Date
    ) async throws {
        try await writer.write { db in
            try db.execute(literal: """
                UPDATE song_phrases
                SET rating = \(rating.rawValue),
                    last_practiced_at = \(practicedAt)
                WHERE id = \(phraseId)
            """)
        }
    }

    func updatePhraseDescription(phraseId: Int64, description: String?) async throws {
        try await writer.write { db in
            try db.execute(
                sql: "UPDATE song_phrases SET description = ? WHERE id = ?",
                arguments: [description, phraseId]
            )
        }
    }

    func deletePhrase(phraseId: Int64) async throws {
        try await writer.write { db in
            try db.execute(sql: "DELETE FROM song_phrases WHERE id = ?", arguments: [phraseId])
        }
    }
}

nonisolated enum YouTubeURL {
    /// Pulls the 11-character video ID out of common YouTube URL shapes.
    static func extractVideoID(from urlString: String) -> String? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let url = URL(string: trimmed) else { return nil }
        let host = url.host?.lowercased() ?? ""

        // youtu.be/<ID>
        if host.contains("youtu.be") {
            let id = url.lastPathComponent
            return id.isEmpty ? nil : id
        }
        // youtube.com/watch?v=<ID>
        if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let v = comps.queryItems?.first(where: { $0.name == "v" })?.value,
           !v.isEmpty {
            return v
        }
        // youtube.com/embed/<ID>  or /shorts/<ID>
        let path = url.path
        for prefix in ["/embed/", "/shorts/", "/v/"] {
            if path.hasPrefix(prefix) {
                let id = String(path.dropFirst(prefix.count))
                if !id.isEmpty { return id.split(separator: "/").first.map(String.init) }
            }
        }
        return nil
    }
}
