import Foundation
import os.log

/// Scans `~/Documents/GuitarPractice/Recordings/` for dated subfolders
/// (`yyyy-MM-dd`) and deletes those older than the configured threshold.
/// `0` means never delete.
nonisolated enum RecordingsCleanup {
    static let userDefaultsKey = "autoDeleteRecordingsAfterDays"
    static let allowedDays: [Int] = [0, 30, 60, 90]

    private static let logger = Logger(subsystem: "com.yiming.GuitarHero", category: "recordings.cleanup")

    static func currentSetting() -> Int {
        UserDefaults.standard.integer(forKey: userDefaultsKey)  // 0 = never
    }

    static func setSetting(_ days: Int) {
        UserDefaults.standard.set(days, forKey: userDefaultsKey)
    }

    static var recordingsRoot: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            .appendingPathComponent("GuitarPractice")
            .appendingPathComponent("Recordings")
    }

    static var backingTracksRoot: URL { BackingTracksManifest.defaultFolder() }

    /// Run at launch. Idempotent — does nothing if setting is 0 or no folders qualify.
    static func runAtLaunch(now: Date = Date()) {
        let days = currentSetting()
        guard days > 0 else { return }
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = .current

        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(
            at: recordingsRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        var deleted = 0
        for dir in dirs {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else { continue }
            guard let date = formatter.date(from: dir.lastPathComponent) else { continue }
            if date < cutoff {
                do {
                    try fm.removeItem(at: dir)
                    deleted += 1
                } catch {
                    logger.error("Failed to delete \(dir.lastPathComponent, privacy: .public): \(String(describing: error), privacy: .public)")
                }
            }
        }
        if deleted > 0 {
            logger.info("Auto-deleted \(deleted) date folder(s) older than \(days) days.")
        }
    }
}
