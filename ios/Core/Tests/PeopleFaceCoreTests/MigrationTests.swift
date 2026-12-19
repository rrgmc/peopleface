import Foundation
import GRDB
import Testing
@testable import PeopleFaceCore

struct MigrationTests {
    @Test(arguments: Shared.versions)
    func sampleOfEveryVersionOpens(version: Int) async throws {
        let folder = try TemporaryFolder()
        let database = try await AppDatabase.open(at: folder.copyOfSample(version))
        #expect(try storedGroups(database) == Shared.expectedGroups(version: version))
        #expect(try await database.queue.read { try Schema.version(of: $0) } == Shared.versions.last)
    }

    /// The same case as in the Android `MigrationTest`.
    @Test func rolesBecomeAdultOrChildAndLabelsMoveToNotes() async throws {
        let folder = try TemporaryFolder()
        let url = try folder.copyOfSample(1)
        try folder.change("sample.db", """
            DELETE FROM persons;
            INSERT INTO persons (id, family_id, name, role, role_label, notes, thumbnail_photo_id, sort_order, created_at) VALUES
                (1, 1, 'João', 'FATHER', '', 'Tall', NULL, 1, 0),
                (2, 1, 'Rita', 'MOTHER', '', '', NULL, 2, 0),
                (3, 1, 'Ana', 'KID', '', '', NULL, 3, 0),
                (4, 1, 'Lu', 'OTHER', 'Grandma', '', NULL, 4, 0),
                (5, 1, 'Rui', 'OTHER', 'Coach', 'Plays tennis', NULL, 5, 0);
            """)
        let database = try await AppDatabase.open(at: url)
        let rows = try await database.queue.read { db in
            try (1...5).map { try #require(try Queries.person(db, id: $0)) }
        }
        #expect(rows.map(\.role) == [.adult, .adult, .child, .adult, .adult])
        #expect(rows.map(\.roleLabel) == ["", "", "", "", ""])
        #expect(rows.map(\.notes) == ["Tall", "", "", "Grandma", "Coach · Plays tennis"])
    }

    @Test func failedMigrationLeavesTheOldVersion() async throws {
        let folder = try TemporaryFolder()
        let url = try folder.copyOfSample(1)
        // The step from 3 to 4 adds this column, so it fails after the first two steps.
        try folder.change("sample.db", "ALTER TABLE origin_groups ADD COLUMN icon BLOB")
        let before = try contentAndSchema(of: url)

        #expect(await errorKind { () throws(DatabaseFileError) in _ = try await AppDatabase.open(at: url) } == "failed")
        #expect(try contentAndSchema(of: url) == before)
        #expect(try await DatabaseQueue(path: url.path()).read { try Schema.version(of: $0) } == 1)
    }

    @Test func databaseOfANewerVersionIsNotOpened() async throws {
        let folder = try TemporaryFolder()
        let url = try folder.copyOfSample(6)
        try folder.change("sample.db", "PRAGMA user_version = 7")
        #expect(
            await errorKind { () throws(DatabaseFileError) in _ = try await AppDatabase.open(at: url) }
                == "newerVersion 7")
    }

    @Test func otherDatabaseIsNotOpened() async throws {
        let folder = try TemporaryFolder()
        try folder.change("other.db", "CREATE TABLE songs (id INTEGER)")
        let url = folder.file("other.db")
        #expect(
            await errorKind { () throws(DatabaseFileError) in _ = try await AppDatabase.open(at: url) }
                == "notPeopleFace")
    }
}

/// All SQL and rows of a database file, as text, to compare two files. The order of the tables does not matter.
func contentAndSchema(of url: URL) throws -> [String] {
    var configuration = Configuration()
    configuration.readonly = true
    return try DatabaseQueue(path: url.path(), configuration: configuration).read { db in
        var result = ["version \(try Schema.version(of: db))"]
        // sqlite_sequence only exists to number new rows.
        let tables = try Row.fetchAll(
            db, sql: "SELECT name, type, sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY name")
        for table in tables {
            let name: String = table["name"]
            result.append("\(table)")
            guard table["type"] == "table" else { continue }
            for row in try Row.fetchAll(db, sql: "SELECT * FROM `\(name)` ORDER BY rowid") {
                result.append(name + row.map { " \($0)=\($1.storage)" }.joined())
            }
        }
        return result
    }
}
