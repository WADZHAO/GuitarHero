import Foundation
import GRDB
import os.log

nonisolated final class AppDatabase: Sendable {
    static let shared: AppDatabase = {
        do {
            return try AppDatabase()
        } catch {
            fatalError("AppDatabase init failed: \(error)")
        }
    }()

    let writer: any DatabaseWriter

    private static let logger = Logger(subsystem: "com.yiming.GuitarHero", category: "database")

    private init() throws {
        let supportDir = try Self.applicationSupportDirectory()
        try FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
        let dbURL = supportDir.appendingPathComponent("practice.sqlite")

        var config = Configuration()
        config.foreignKeysEnabled = true

        let queue = try DatabaseQueue(path: dbURL.path, configuration: config)
        try Migrations.migrator.migrate(queue)
        self.writer = queue

        Self.logger.info("Database ready at \(dbURL.path, privacy: .public)")
    }

    private static func applicationSupportDirectory() throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return base.appendingPathComponent("GuitarHero", isDirectory: true)
    }
}
