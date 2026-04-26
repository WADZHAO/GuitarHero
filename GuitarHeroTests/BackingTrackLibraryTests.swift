import Foundation
import Testing
@testable import GuitarHero

struct BackingTrackLibraryTests {

    @Test func emptyFolderProducesEmptyList() async throws {
        let folder = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        let rows = await BackingTrackLibrary.reconcile(at: folder)
        #expect(rows.isEmpty)
    }

    @Test func mediaWithoutManifestUsesDefaults() async throws {
        let folder = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeFakeAudio(named: "blues.mp3", in: folder)
        try writeFakeAudio(named: "rock.m4a", in: folder)
        try writeFakeAudio(named: "ballad.wav", in: folder)
        try writeFakeAudio(named: "ignored.txt", in: folder)

        let rows = await BackingTrackLibrary.reconcile(at: folder)
        #expect(rows.count == 3)
        #expect(rows.allSatisfy { $0.feel == .other })
        #expect(rows.allSatisfy { $0.key == "?" })
        #expect(rows.allSatisfy { $0.tempo == 0 })
        let titles = Set(rows.map(\.title))
        #expect(titles == ["blues", "rock", "ballad"])
    }

    @Test func manifestEnrichesMatchingFiles() async throws {
        let folder = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeFakeAudio(named: "shuffle-A.mp3", in: folder)
        try writeFakeAudio(named: "extra.mp3", in: folder)

        try writeManifest(in: folder, json: """
        {
          "tracks": [
            {"filename": "shuffle-A.mp3", "title": "Blues shuffle in A",
             "key": "A", "tempo": 90, "feel": "blues_shuffle"}
          ]
        }
        """)

        let rows = await BackingTrackLibrary.reconcile(at: folder)
        let shuffle = rows.first { $0.filePath.hasSuffix("shuffle-A.mp3") }
        let extra   = rows.first { $0.filePath.hasSuffix("extra.mp3") }

        #expect(shuffle?.title == "Blues shuffle in A")
        #expect(shuffle?.key == "A")
        #expect(shuffle?.tempo == 90)
        #expect(shuffle?.feel == .bluesShuffle)

        // Files not in the manifest still appear with defaults.
        #expect(extra?.title == "extra")
        #expect(extra?.feel == .other)
    }

    @Test func manifestEntryWithoutFileIsIgnored() async throws {
        let folder = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeFakeAudio(named: "exists.mp3", in: folder)
        try writeManifest(in: folder, json: """
        {
          "tracks": [
            {"filename": "missing.mp3", "title": "Nope", "feel": "rock"}
          ]
        }
        """)

        let rows = await BackingTrackLibrary.reconcile(at: folder)
        #expect(rows.count == 1)
        #expect(rows.first?.title == "exists")
    }

    @Test func malformedManifestFallsBackGracefully() async throws {
        let folder = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeFakeAudio(named: "a.mp3", in: folder)
        try writeManifest(in: folder, json: "{ this is not valid json")

        let rows = await BackingTrackLibrary.reconcile(at: folder)
        #expect(rows.count == 1)
        #expect(rows.first?.title == "a")
    }

    @Test func unknownFeelStringFallsBackToOther() async throws {
        let folder = try makeTempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeFakeAudio(named: "weird.mp3", in: folder)
        try writeManifest(in: folder, json: """
        {
          "tracks": [
            {"filename": "weird.mp3", "feel": "polka"}
          ]
        }
        """)

        let rows = await BackingTrackLibrary.reconcile(at: folder)
        #expect(rows.first?.feel == .other)
    }

    // MARK: - Test helpers

    private func makeTempFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("GuitarHeroTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func writeFakeAudio(named name: String, in folder: URL) throws {
        let url = folder.appendingPathComponent(name)
        // The reconcile function only checks extension + filename. Duration falls back to 0.
        try Data().write(to: url)
    }

    private func writeManifest(in folder: URL, json: String) throws {
        let url = folder.appendingPathComponent(BackingTracksManifest.manifestName)
        try json.write(to: url, atomically: true, encoding: .utf8)
    }
}
