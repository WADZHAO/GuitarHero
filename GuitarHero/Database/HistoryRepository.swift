import AVFoundation
import CoreMedia
import Foundation
import GRDB

/// Engine-friendly slice of a `session_blocks` row joined with whichever entity
/// names the block (skill / phrase / song). Powers the marker strip on the
/// session playback view.
nonisolated struct BlockSummary: Identifiable, Hashable, Sendable {
    let id: Int64
    let label: String
    let kind: PlannedBlock.Kind
    let offsetSec: Double
    let durationSec: Double
    let rating: BlockRating?
    let track: Track?
}

nonisolated struct HistorySession: Identifiable, Hashable, Sendable {
    var id: Int64 { sessionId }
    let sessionId: Int64
    let date: Date
    let recordingURL: URL
    let actualDurationMin: Int
    let guitar: GuitarUsed
    let blockCount: Int
}

nonisolated struct AdhocRecording: Identifiable, Hashable, Sendable {
    enum Kind: Sendable, Hashable { case jam, phrase }
    var id: String { url.path }
    let url: URL
    let date: Date
    let kind: Kind
    let durationSec: Double
}

nonisolated struct HistoryRepository {
    let writer: any DatabaseWriter

    /// Sessions with a recording on disk, newest first.
    func fetchSessions(limit: Int = 200) async throws -> [HistorySession] {
        try await writer.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT s.id AS id, s.date AS date, s.recording_path AS path,
                       s.actual_duration_min AS mins, s.guitar_used AS guitar,
                       COUNT(b.id) AS blocks
                FROM sessions s
                LEFT JOIN session_blocks b ON b.session_id = s.id
                WHERE s.recording_path IS NOT NULL
                GROUP BY s.id
                ORDER BY s.date DESC
                LIMIT ?
            """, arguments: [limit])
            return rows.compactMap { r -> HistorySession? in
                guard let sid: Int64 = r["id"],
                      let date: Date = r["date"],
                      let path: String = r["path"],
                      let guitarRaw: String = r["guitar"],
                      let guitar = GuitarUsed(rawValue: guitarRaw)
                else { return nil }
                let url = URL(fileURLWithPath: path)
                guard FileManager.default.fileExists(atPath: url.path) else { return nil }
                return HistorySession(
                    sessionId: sid, date: date, recordingURL: url,
                    actualDurationMin: r["mins"] ?? 0,
                    guitar: guitar,
                    blockCount: r["blocks"] ?? 0
                )
            }
        }
    }

    /// Block summaries for a session, ordered by their offset within the recording.
    func fetchBlocks(forSession sessionId: Int64) async throws -> [BlockSummary] {
        try await writer.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT b.id AS id,
                       b.duration_min AS mins,
                       b.started_at_offset_sec AS offset,
                       b.exercise_type AS kind,
                       b.rating AS rating,
                       sk.track AS sk_track,
                       COALESCE(sk.name,
                                CASE WHEN sp.description IS NOT NULL AND sp.description != ''
                                     THEN sg.title || ' — ' || sp.description
                                     ELSE sg.title
                                END,
                                '(unnamed)') AS label
                FROM session_blocks b
                LEFT JOIN skills sk ON sk.id = b.skill_id
                LEFT JOIN song_phrases sp ON sp.id = b.phrase_id
                LEFT JOIN songs sg ON sg.id = sp.song_id
                WHERE b.session_id = ?
                ORDER BY b.started_at_offset_sec ASC, b.id ASC
            """, arguments: [sessionId])
            return rows.compactMap { r -> BlockSummary? in
                guard let id: Int64 = r["id"],
                      let mins: Int = r["mins"],
                      let offset: Double = r["offset"],
                      let kindRaw: String = r["kind"]
                else { return nil }
                let kind = PlannedBlock.Kind(rawValue: kindRaw) ?? .regular
                let ratingRaw: String? = r["rating"]
                let rating = ratingRaw.flatMap { BlockRating(rawValue: $0) }
                let trackRaw: String? = r["sk_track"]
                let track = trackRaw.flatMap { Track(rawValue: $0) }
                let label: String = r["label"] ?? "(unnamed)"
                return BlockSummary(
                    id: id, label: label, kind: kind,
                    offsetSec: offset, durationSec: Double(mins) * 60,
                    rating: rating, track: track
                )
            }
        }
    }
}

/// Filesystem scan for jam- and phrase- recordings (no DB row binding).
nonisolated enum AdhocRecordingScanner {
    static func scan() async -> [AdhocRecording] {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let root = docs.appendingPathComponent("GuitarPractice").appendingPathComponent("Recordings")
        let fm = FileManager.default
        guard let dateDirs = try? fm.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var out: [AdhocRecording] = []
        for dir in dateDirs {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else { continue }
            guard let files = try? fm.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for url in files where url.pathExtension.lowercased() == "m4a" {
                let name = url.lastPathComponent
                let kind: AdhocRecording.Kind?
                if name.hasPrefix("jam-") { kind = .jam }
                else if name.hasPrefix("phrase-") { kind = .phrase }
                else { kind = nil }
                guard let kind else { continue }
                let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey])
                    .contentModificationDate) ?? Date.distantPast
                let duration = (try? await audioDuration(at: url)) ?? 0
                out.append(AdhocRecording(url: url, date: date, kind: kind, durationSec: duration))
            }
        }
        return out.sorted { $0.date > $1.date }
    }

    private static func audioDuration(at url: URL) async throws -> Double {
        let asset = AVURLAsset(url: url)
        let cm = try await asset.load(.duration)
        guard cm.isValid, !cm.isIndefinite else { return 0 }
        let s = CMTimeGetSeconds(cm)
        return s.isFinite ? s : 0
    }
}
