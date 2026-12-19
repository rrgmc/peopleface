import GRDB

/// Brings a database of an older version to the newest one, with the same SQL as `AppDatabase.kt`.
///
/// The version is `PRAGMA user_version`, as Room keeps it. GRDB's `DatabaseMigrator` is not used on purpose:
/// it records migrations in a table of its own, which a file from Android lacks.
enum Migrations {
    /// The step at position 0 goes from version 1 to 2, and so on.
    static let steps: [@Sendable (Database) throws -> Void] = [
        from1To2, from2To3, from3To4, from4To5, from5To6,
    ]

    /// Runs the missing steps in one transaction: after an error, the database still has its old version.
    /// Call it outside a transaction.
    static func run(_ db: Database) throws {
        let oldVersion = try Schema.version(of: db)
        guard oldVersion < Schema.version else { return }
        guard oldVersion >= 1 else { throw DatabaseFileError.notPeopleFace }

        // Room also turns foreign keys on only after the migrations. This has no effect inside a transaction.
        let foreignKeys = try Bool.fetchOne(db, sql: "PRAGMA foreign_keys") ?? false
        try db.execute(sql: "PRAGMA foreign_keys = OFF")
        defer { try? db.execute(sql: "PRAGMA foreign_keys = \(foreignKeys ? "ON" : "OFF")") }

        try db.inTransaction(.immediate) {
            for version in oldVersion..<Schema.version {
                try steps[version - 1](db)
                try Schema.setVersion(version + 1, db)
            }
            for sql in Schema.setupQueries { try db.execute(sql: sql) }
            try Schema.check(db)
            return .commit
        }
    }

    /// Roles became only adult or child. The free-text label of other people ("Grandma", "Coach") moves to the
    /// start of their notes.
    @Sendable private static func from1To2(_ db: Database) throws {
        try db.execute(sql: """
            UPDATE persons SET
                notes = CASE
                    WHEN TRIM(role_label) = '' THEN notes
                    WHEN TRIM(notes) = '' THEN TRIM(role_label)
                    ELSE TRIM(role_label) || ' · ' || notes
                END,
                role_label = '',
                role = CASE role WHEN 'KID' THEN 'CHILD' ELSE 'ADULT' END
            """)
    }

    /// A table of tags for each group, and an optional tag on each family.
    @Sendable private static func from2To3(_ db: Database) throws {
        try db.execute(sql: """
            CREATE TABLE IF NOT EXISTS `tags` (`id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, \
            `group_id` INTEGER NOT NULL, `name` TEXT NOT NULL, `color` INTEGER NOT NULL, \
            `created_at` INTEGER NOT NULL, FOREIGN KEY(`group_id`) REFERENCES `origin_groups`(`id`) \
            ON UPDATE NO ACTION ON DELETE CASCADE )
            """)
        try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_tags_group_id` ON `tags` (`group_id`)")
        try db.execute(sql: """
            ALTER TABLE `families` ADD COLUMN `tag_id` INTEGER DEFAULT NULL \
            REFERENCES `tags`(`id`) ON UPDATE NO ACTION ON DELETE SET NULL
            """)
        try db.execute(sql: "CREATE INDEX IF NOT EXISTS `index_families_tag_id` ON `families` (`tag_id`)")
    }

    /// An optional icon for groups.
    @Sendable private static func from3To4(_ db: Database) throws {
        try db.execute(sql: "ALTER TABLE `origin_groups` ADD COLUMN `icon` BLOB DEFAULT NULL")
    }

    /// The name of a person can be a placeholder until the real name is known.
    @Sendable private static func from4To5(_ db: Database) throws {
        try db.execute(sql: "ALTER TABLE `persons` ADD COLUMN `is_placeholder` INTEGER NOT NULL DEFAULT 0")
    }

    /// The position of families in the group, for ordering them by hand.
    @Sendable private static func from5To6(_ db: Database) throws {
        try db.execute(sql: "ALTER TABLE `families` ADD COLUMN `sort_order` INTEGER NOT NULL DEFAULT 0")
    }
}
