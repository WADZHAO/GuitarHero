import Foundation

/// On-disk JSON describing backing tracks. Lives at
/// ~/Documents/GuitarPractice/BackingTracks/tracks.json.
nonisolated struct BackingTracksManifest: Codable, Sendable {
    var tracks: [Entry]

    struct Entry: Codable, Sendable, Hashable {
        var filename: String
        var title: String?
        var key: String?
        var tempo: Int?
        var feel: String?
    }
}

nonisolated extension BackingTracksManifest {
    static let supportedExtensions: Set<String> = ["mp3", "m4a", "wav"]
    static let folderName = "BackingTracks"
    static let manifestName = "tracks.json"

    static func defaultFolder() -> URL {
        let documents = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask
        ).first!
        return documents
            .appendingPathComponent("GuitarPractice", isDirectory: true)
            .appendingPathComponent(folderName, isDirectory: true)
    }
}
