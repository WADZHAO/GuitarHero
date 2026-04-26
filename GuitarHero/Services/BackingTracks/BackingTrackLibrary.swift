import AVFoundation
import CoreMedia
import Foundation
import os.log

/// Reads the BackingTracks folder + sidecar manifest and produces `BackingTrack` rows.
/// Filesystem + JSON are the source of truth; the DB table is a cache rebuilt on launch.
nonisolated enum BackingTrackLibrary {

    private static let logger = Logger(subsystem: "com.yiming.GuitarHero", category: "backingTracks")

    /// Top-level entry: ensure the folder exists, scan it, return the row list to persist.
    /// Pure with respect to a given folder URL; tests pass a temp folder.
    static func reconcile(at folder: URL) async -> [BackingTrack] {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)

        let manifestEntries = readManifest(in: folder)?.tracks ?? []
        let mediaFiles = listMediaFiles(in: folder)

        // Index manifest entries by filename for fast lookup.
        let entriesByName = Dictionary(uniqueKeysWithValues: manifestEntries.compactMap { e -> (String, BackingTracksManifest.Entry)? in
            (e.filename, e)
        })

        var rows: [BackingTrack] = []
        rows.reserveCapacity(mediaFiles.count)

        for fileURL in mediaFiles {
            let name = fileURL.lastPathComponent
            let manifest = entriesByName[name]
            let duration = (try? await audioDuration(at: fileURL)) ?? 0

            let title = manifest?.title ?? fileURL.deletingPathExtension().lastPathComponent
            let key = manifest?.key ?? "?"
            let tempo = manifest?.tempo ?? 0
            let feelRaw = manifest?.feel ?? TrackFeel.other.rawValue
            let feel = TrackFeel(rawValue: feelRaw) ?? .other

            rows.append(BackingTrack(
                id: nil,
                title: title,
                key: key,
                tempo: tempo,
                feel: feel,
                filePath: fileURL.path,
                durationSec: duration
            ))
        }

        // Warn (log only) for manifest entries pointing at missing files.
        let mediaNames = Set(mediaFiles.map { $0.lastPathComponent })
        for entry in manifestEntries where !mediaNames.contains(entry.filename) {
            logger.warning("tracks.json references missing file: \(entry.filename, privacy: .public)")
        }

        return rows.sorted { lhs, rhs in
            if lhs.feel.rawValue != rhs.feel.rawValue { return lhs.feel.rawValue < rhs.feel.rawValue }
            if lhs.key != rhs.key { return lhs.key < rhs.key }
            return lhs.tempo < rhs.tempo
        }
    }

    // MARK: - Helpers

    static func readManifest(in folder: URL) -> BackingTracksManifest? {
        let url = folder.appendingPathComponent(BackingTracksManifest.manifestName)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(BackingTracksManifest.self, from: data)
        } catch {
            logger.error("Failed to parse tracks.json: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    static func listMediaFiles(in folder: URL) -> [URL] {
        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return []
        }
        return contents.filter {
            BackingTracksManifest.supportedExtensions.contains(
                $0.pathExtension.lowercased()
            )
        }
    }

    /// AVURLAsset duration via the async load API. Returns nil if unreadable;
    /// caller falls back to 0.
    static func audioDuration(at url: URL) async throws -> Double? {
        let asset = AVURLAsset(url: url)
        let cm = try await asset.load(.duration)
        guard cm.isValid, !cm.isIndefinite else { return nil }
        let seconds = CMTimeGetSeconds(cm)
        return seconds.isFinite ? seconds : nil
    }
}
