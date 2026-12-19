import Foundation
import GRDB

/// The newest version of the database, shared with the Android app. The SQL is copied from the newest file
/// in `app/schemas/`, and `SchemaTests` fails when the two differ.
enum Schema {
    static let version = 6

    static let tables = ["origin_groups", "families", "persons", "photos", "tags"]

    static let createSql = [
        "CREATE TABLE IF NOT EXISTS `origin_groups` (`id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, `name` TEXT NOT NULL, `notes` TEXT NOT NULL, `icon` BLOB, `created_at` INTEGER NOT NULL)",
        "CREATE TABLE IF NOT EXISTS `families` (`id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, `group_id` INTEGER NOT NULL, `name` TEXT NOT NULL, `notes` TEXT NOT NULL, `tag_id` INTEGER, `created_at` INTEGER NOT NULL, `sort_order` INTEGER NOT NULL DEFAULT 0, FOREIGN KEY(`group_id`) REFERENCES `origin_groups`(`id`) ON UPDATE NO ACTION ON DELETE CASCADE , FOREIGN KEY(`tag_id`) REFERENCES `tags`(`id`) ON UPDATE NO ACTION ON DELETE SET NULL )",
        "CREATE INDEX IF NOT EXISTS `index_families_group_id` ON `families` (`group_id`)",
        "CREATE INDEX IF NOT EXISTS `index_families_tag_id` ON `families` (`tag_id`)",
        "CREATE TABLE IF NOT EXISTS `persons` (`id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, `family_id` INTEGER NOT NULL, `name` TEXT NOT NULL, `role` TEXT NOT NULL, `role_label` TEXT NOT NULL, `notes` TEXT NOT NULL, `thumbnail_photo_id` INTEGER, `sort_order` INTEGER NOT NULL, `created_at` INTEGER NOT NULL, `is_placeholder` INTEGER NOT NULL DEFAULT 0, FOREIGN KEY(`family_id`) REFERENCES `families`(`id`) ON UPDATE NO ACTION ON DELETE CASCADE )",
        "CREATE INDEX IF NOT EXISTS `index_persons_family_id` ON `persons` (`family_id`)",
        "CREATE TABLE IF NOT EXISTS `photos` (`id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, `person_id` INTEGER NOT NULL, `image` BLOB NOT NULL, `thumb` BLOB NOT NULL, `created_at` INTEGER NOT NULL, FOREIGN KEY(`person_id`) REFERENCES `persons`(`id`) ON UPDATE NO ACTION ON DELETE CASCADE )",
        "CREATE INDEX IF NOT EXISTS `index_photos_person_id` ON `photos` (`person_id`)",
        "CREATE TABLE IF NOT EXISTS `tags` (`id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, `group_id` INTEGER NOT NULL, `name` TEXT NOT NULL, `color` INTEGER NOT NULL, `created_at` INTEGER NOT NULL, FOREIGN KEY(`group_id`) REFERENCES `origin_groups`(`id`) ON UPDATE NO ACTION ON DELETE CASCADE )",
        "CREATE INDEX IF NOT EXISTS `index_tags_group_id` ON `tags` (`group_id`)",
    ]

    /// These write the identity hash, which Room on Android checks when it opens the file.
    static let setupQueries = [
        "CREATE TABLE IF NOT EXISTS room_master_table (id INTEGER PRIMARY KEY,identity_hash TEXT)",
        "INSERT OR REPLACE INTO room_master_table (id,identity_hash) VALUES(42, 'c673025b0a469251fa43cb83414fa412')",
    ]

    /// Creates the tables in an empty database. Call it in a transaction.
    static func create(_ db: Database) throws {
        for sql in createSql + setupQueries { try db.execute(sql: sql) }
        try setVersion(version, db)
    }

    static func version(of db: Database) throws -> Int {
        try Int.fetchOne(db, sql: "PRAGMA user_version") ?? 0
    }

    static func setVersion(_ version: Int, _ db: Database) throws {
        try db.execute(sql: "PRAGMA user_version = \(version)")
    }

    /// Throws unless the tables have exactly the columns, indexes and foreign keys of the newest version.
    /// Room makes the same check on Android after a migration.
    static func check(_ db: Database) throws {
        let expected = try DatabaseQueue().write { reference in
            try create(reference)
            return try tables.map { try TableShape(of: $0, in: reference) }
        }
        guard try tables.map({ try TableShape(of: $0, in: db) }) == expected else {
            throw DatabaseFileError.notPeopleFace
        }
    }
}

/// What a table looks like, without the order of its columns: a migration adds columns at the end.
struct TableShape: Equatable {
    struct Column: Hashable {
        var name: String
        var type: String
        var notNull: Bool
        var defaultValue: String?
        var isPrimaryKey: Bool
    }

    struct Index: Hashable {
        var name: String
        var isUnique: Bool
        var columns: [String]
    }

    struct ForeignKey: Hashable {
        var table: String
        var onDelete: String
        var onUpdate: String
        var from: String
        var to: String?
    }

    var columns: Set<Column>
    var indexes: Set<Index>
    var foreignKeys: Set<ForeignKey>
}

extension TableShape {
    init(of table: String, in db: Database) throws {
        columns = try Set(Row.fetchAll(db, sql: "SELECT * FROM pragma_table_info(?)", arguments: [table]).map { row in
            // "DEFAULT NULL", which migrations write, means the same as no default.
            let defaultValue: String? = row["dflt_value"]
            return Column(
                name: row["name"], type: row["type"], notNull: row["notnull"],
                defaultValue: defaultValue == "NULL" ? nil : defaultValue, isPrimaryKey: row["pk"])
        })
        indexes = try Set(
            Row.fetchAll(db, sql: "SELECT * FROM pragma_index_list(?)", arguments: [table]).map { row in
                let name: String = row["name"]
                return try Index(
                    name: name, isUnique: row["unique"],
                    columns: String?.fetchAll(
                        db, sql: "SELECT name FROM pragma_index_info(?) ORDER BY seqno", arguments: [name]
                    ).map { $0 ?? "" })
            })
        foreignKeys = try Set(
            Row.fetchAll(db, sql: "SELECT * FROM pragma_foreign_key_list(?)", arguments: [table]).map { row in
                ForeignKey(
                    table: row["table"], onDelete: row["on_delete"], onUpdate: row["on_update"],
                    from: row["from"], to: row["to"])
            })
    }
}
