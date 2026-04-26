import Foundation
import GRDB

nonisolated enum Migrations {
    static var migrator: DatabaseMigrator {
        var m = DatabaseMigrator()

        #if DEBUG
        m.eraseDatabaseOnSchemaChange = true
        #endif

        m.registerMigration("v1") { db in
            try db.create(table: "skills") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text).notNull()
                t.column("track", .text).notNull()
                t.column("guitar_compatibility", .text).notNull()
                t.column("current_level", .integer).notNull().defaults(to: 1)
                t.column("bpm_ceiling", .integer)
                t.column("last_practiced_at", .datetime)
                t.column("created_at", .datetime).notNull()
            }

            try db.create(table: "sessions") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("date", .datetime).notNull()
                t.column("guitar_used", .text).notNull()
                t.column("planned_duration_min", .integer).notNull()
                t.column("actual_duration_min", .integer)
                t.column("recording_path", .text)
                t.column("notes", .text)
            }

            try db.create(table: "session_blocks") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("session_id", .integer).notNull()
                    .references("sessions", onDelete: .cascade)
                t.column("skill_id", .integer).notNull()
                    .references("skills", onDelete: .restrict)
                t.column("duration_min", .integer).notNull()
                t.column("exercise_type", .text).notNull()
                t.column("rating", .text)
                t.column("bpm_achieved", .integer)
                t.column("notes", .text)
            }

            try db.create(table: "songs") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("title", .text).notNull()
                t.column("artist", .text)
                t.column("source_url", .text)
                t.column("difficulty", .integer)
                t.column("status", .text).notNull().defaults(to: "learning")
            }

            try db.create(table: "song_phrases") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("song_id", .integer).notNull()
                    .references("songs", onDelete: .cascade)
                t.column("order_index", .integer).notNull()
                t.column("start_timestamp", .double).notNull()
                t.column("end_timestamp", .double).notNull()
                t.column("description", .text)
                t.column("difficulty", .integer)
                t.column("rating", .text)
                t.column("last_practiced_at", .datetime)
            }

            try db.create(table: "backing_tracks") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("title", .text).notNull()
                t.column("key", .text).notNull()
                t.column("tempo", .integer).notNull()
                t.column("feel", .text).notNull()
                t.column("file_path", .text).notNull()
                t.column("duration_sec", .double).notNull()
            }

            try db.create(table: "alerts_muted") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("skill_id", .integer).notNull()
                    .references("skills", onDelete: .cascade)
                t.column("alert_type", .text).notNull()
                t.column("muted_until", .datetime).notNull()
            }
        }

        m.registerMigration("v2_priority_and_seed") { db in
            try db.alter(table: "skills") { t in
                t.add(column: "priority", .integer).notNull().defaults(to: 1)
            }

            let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM skills") ?? 0
            guard count == 0 else { return }

            let now = Date()
            // (name, track, guitar_compatibility, bpm_ceiling, priority)
            let seeds: [(String, String, String, Int?, Int)] = [
                // Technique
                ("Chromatic 1-2-3-4 warmup", "technique", "both", 80, 4),
                ("Alternate picking on a single string", "technique", "both", 100, 3),
                ("Pentatonic box 1 (asc/desc)", "technique", "both", 90, 4),
                ("Three-note-per-string patterns", "technique", "both", 80, 2),
                ("Bending accuracy drill", "technique", "electric", 70, 3),
                ("Vibrato", "technique", "electric", nil, 3),
                ("Legato (hammer-ons & pull-offs)", "technique", "both", 90, 3),
                ("String skipping", "technique", "both", 80, 2),
                ("Fingerpicking patterns", "technique", "acoustic", 80, 3),
                ("Travis picking", "technique", "acoustic", 70, 2),
                // Vocabulary
                ("Blues box 1 licks", "vocabulary", "both", nil, 4),
                ("Minor pentatonic phrasing", "vocabulary", "both", nil, 3),
                ("Blues turnarounds", "vocabulary", "both", nil, 3),
                ("Call-and-response phrases", "vocabulary", "both", nil, 2),
                ("Melodic rock phrasing", "vocabulary", "both", nil, 2),
            ]
            for (name, track, gc, bpm, priority) in seeds {
                try db.execute(literal: """
                    INSERT INTO skills (name, track, guitar_compatibility, current_level, bpm_ceiling, priority, created_at)
                    VALUES (\(name), \(track), \(gc), 1, \(bpm), \(priority), \(now))
                """)
            }
        }

        m.registerMigration("v3_kind_phrase_blocks_priority") { db in
            // 1. songs.priority
            try db.alter(table: "songs") { t in
                t.add(column: "priority", .integer).notNull().defaults(to: 3)
            }

            // 2. skills.kind (real | pseudo)
            try db.alter(table: "skills") { t in
                t.add(column: "kind", .text).notNull().defaults(to: "real")
            }

            // 3. session_blocks rebuild: nullable skill_id, nullable session_id,
            //    add phrase_id, CHECK that exactly one of skill_id/phrase_id is set.
            try db.execute(sql: """
                CREATE TABLE session_blocks_new (
                  id INTEGER PRIMARY KEY AUTOINCREMENT,
                  session_id INTEGER REFERENCES sessions(id) ON DELETE CASCADE,
                  skill_id INTEGER REFERENCES skills(id) ON DELETE RESTRICT,
                  phrase_id INTEGER REFERENCES song_phrases(id) ON DELETE CASCADE,
                  duration_min INTEGER NOT NULL,
                  exercise_type TEXT NOT NULL,
                  rating TEXT,
                  bpm_achieved INTEGER,
                  notes TEXT,
                  CHECK ((skill_id IS NULL) <> (phrase_id IS NULL))
                )
            """)
            try db.execute(sql: """
                INSERT INTO session_blocks_new (id, session_id, skill_id, phrase_id, duration_min, exercise_type, rating, bpm_achieved, notes)
                SELECT id, session_id, skill_id, NULL, duration_min, exercise_type, rating, bpm_achieved, notes
                FROM session_blocks
            """)
            try db.execute(sql: "DROP TABLE session_blocks")
            try db.execute(sql: "ALTER TABLE session_blocks_new RENAME TO session_blocks")

            // 4. Seed three improvisation pseudo-skills.
            let now = Date()
            let pseudoSeeds: [(String, String, String, Int, String)] = [
                // (name, track, guitar_compat, priority, kind)
                ("Improvisation: blues",  "improvisation", "both", 3, "pseudo"),
                ("Improvisation: rock",   "improvisation", "both", 3, "pseudo"),
                ("Improvisation: ballad", "improvisation", "both", 3, "pseudo"),
            ]
            for (name, track, gc, priority, kind) in pseudoSeeds {
                try db.execute(literal: """
                    INSERT INTO skills (name, track, guitar_compatibility, current_level, bpm_ceiling, priority, kind, created_at)
                    VALUES (\(name), \(track), \(gc), 1, NULL, \(priority), \(kind), \(now))
                """)
            }
        }

        m.registerMigration("v4_block_offset") { db in
            // Per-block start offset within the session's recording, in seconds.
            // Zero for legacy rows (no scrub-jump for sessions recorded pre-M5).
            try db.alter(table: "session_blocks") { t in
                t.add(column: "started_at_offset_sec", .double).notNull().defaults(to: 0)
            }
        }

        return m
    }
}
