import Foundation
import GRDB
import Testing
@testable import PeopleFaceCore

struct BackupTests {
    private let folder: TemporaryFolder
    /// The database of the app, with one group of its own.
    private let database: AppDatabase
    private let current = [SharedGroup(name: "Book club", notes: "Old data", icon: true, tags: [], families: [])]

    init() async throws {
        folder = try TemporaryFolder()
        database = try await AppDatabase.open(at: folder.file("app/peopleface.db"))
        try insert(current, into: database)
    }

    /// Imports a file that must be refused, and checks that this changed nothing.
    private func expectRefused(_ url: URL, _ kind: String, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        #expect(
            await errorKind { () throws(DatabaseFileError) in try await database.importBackup(from: url) } == kind,
            sourceLocation: sourceLocation)
        #expect(try storedGroups(database) == current, sourceLocation: sourceLocation)
        try expectNoOtherFiles(sourceLocation: sourceLocation)
    }

    private func expectNoOtherFiles(sourceLocation: SourceLocation = #_sourceLocation) throws {
        let names = try Set(FileManager.default.contentsOfDirectory(atPath: folder.file("app").path()))
        #expect(names.subtracting(["peopleface.db", "peopleface.db-journal"]) == [], sourceLocation: sourceLocation)
    }

    @Test func fileSizeIsThatOfTheFileNow() async throws {
        let before = try #require(database.fileSize)
        try await database.importBackup(from: Shared.database(version: 6))
        let file = try Data(contentsOf: folder.file("app/peopleface.db"))
        #expect(database.fileSize == Int64(file.count))
        #expect(file.count > before)
    }

    // MARK: Import

    @Test(arguments: Shared.versions)
    func sampleOfEveryVersionIsImported(version: Int) async throws {
        let before = try Data(contentsOf: Shared.database(version: version))
        try await database.importBackup(from: Shared.database(version: version))
        #expect(try storedGroups(database) == Shared.expectedGroups(version: version))
        #expect(try await database.queue.read { try Schema.version(of: $0) } == Shared.versions.last)
        #expect(try Data(contentsOf: Shared.database(version: version)) == before)
        try expectNoOtherFiles()

        // The file on disk has the content too, not only the open connection.
        try database.queue.close()
        let reopened = try await AppDatabase.open(at: folder.file("app/peopleface.db"))
        #expect(try storedGroups(reopened) == Shared.expectedGroups(version: version))
    }

    @Test func observationGoesOnAfterImports() async throws {
        var groups = database.groups().makeAsyncIterator()
        #expect(try await groups.next()?.map(\.group.name) == ["Book club"])
        try await database.importBackup(from: Shared.database(version: 2))
        #expect(try await groups.next()?.map(\.group.name) == ["Colégio Aurora", "Tennis club"])

        // Later changes are seen too, and foreign keys still work.
        try await database.queue.write { try $0.execute(sql: "DELETE FROM origin_groups WHERE name = 'Colégio Aurora'") }
        let left = try #require(try await groups.next())
        #expect(left.map(\.group.name) == ["Tennis club"])
        #expect(try await database.queue.read { try Queries.allPersonRows($0).map(\.person.name) } == ["Wilson"])

        try await database.importBackup(from: Shared.database(version: 6))
        #expect(try await groups.next()?.map(\.personCount) == [7, 1])
    }

    /// Uses the database the way a screen of the app does.
    @MainActor @Test func mainActorCanObserveAndImport() async throws {
        var seen: [[String]] = []
        for try await groups in database.groups() {
            seen.append(groups.map(\.group.name))
            if seen.count == 2 { break }
            try await database.importBackup(from: Shared.database(version: 6))
        }
        #expect(seen == [["Book club"], ["Colégio Aurora", "Tennis club"]])
    }

    @Test func backupWithOtherFileSettingsIsImported() async throws {
        _ = try folder.copyOfSample(3)
        try folder.change("sample.db", "PRAGMA page_size = 1024; VACUUM; PRAGMA journal_mode = WAL;")
        try await database.importBackup(from: folder.file("sample.db"))
        #expect(try storedGroups(database) == Shared.expectedGroups(version: 3))
        let mode = try await database.queue.read { try String.fetchOne($0, sql: "PRAGMA journal_mode") }
        #expect(mode == "truncate")
    }

    @Test func fileThatIsNotSQLiteIsRefused() async throws {
        let contents = [
            Data(), Data("SQLite".utf8), Data("This is a text file, and not a database.".utf8),
            Data("SQLite format 3\0 and then something else".utf8), try Shared.picture("0"),
        ]
        for content in contents {
            try content.write(to: folder.file("file.db"))
            try await expectRefused(folder.file("file.db"), "notPeopleFace")
        }
        try await expectRefused(folder.url, "notPeopleFace")
        try await expectRefused(folder.file("missing.db"), "failed")
    }

    @Test func databaseWithoutTheFourTablesIsRefused() async throws {
        try folder.change("other.db", "CREATE TABLE songs (id INTEGER); PRAGMA user_version = 6")
        try await expectRefused(folder.file("other.db"), "notPeopleFace")
        for table in ["origin_groups", "families", "persons", "photos"] {
            _ = try folder.copyOfSample(6, name: "\(table).db")
            try folder.change("\(table).db", "PRAGMA foreign_keys = OFF; DROP TABLE \(table)")
            try await expectRefused(folder.file("\(table).db"), "notPeopleFace")
        }
    }

    @Test func databaseWithOtherColumnsOrWithoutVersionIsRefused() async throws {
        _ = try folder.copyOfSample(6, name: "column.db")
        try folder.change("column.db", "ALTER TABLE persons DROP COLUMN notes")
        try await expectRefused(folder.file("column.db"), "notPeopleFace")
        _ = try folder.copyOfSample(6, name: "version.db")
        try folder.change("version.db", "PRAGMA user_version = 0")
        try await expectRefused(folder.file("version.db"), "notPeopleFace")
    }

    @Test func newerVersionIsRefused() async throws {
        _ = try folder.copyOfSample(6)
        try folder.change("sample.db", "PRAGMA user_version = 7")
        try await expectRefused(folder.file("sample.db"), "newerVersion 7")
    }

    @Test(arguments: [4096, 10_000, 65_536, 131_071])
    func truncatedFileIsRefused(size: Int) async throws {
        try Data(contentsOf: Shared.database(version: 6)).prefix(size).write(to: folder.file("part.db"))
        try await expectRefused(folder.file("part.db"), "damaged")
    }

    @Test func unreadableRowsAreRefused() async throws {
        let changes = [
            "UPDATE persons SET role = 'ROBOT' WHERE name = 'Bia'",
            "UPDATE tags SET color = 99999999999",
            "UPDATE photos SET created_at = 'yesterday'",
        ]
        for (number, sql) in changes.enumerated() {
            _ = try folder.copyOfSample(6, name: "\(number).db")
            try folder.change("\(number).db", sql)
            try await expectRefused(folder.file("\(number).db"), "damaged")
        }
    }

    @Test func databaseWithItsOwnCodeIsRefused() async throws {
        let additions = [
            "CREATE TRIGGER t AFTER UPDATE ON persons BEGIN DELETE FROM photos; END",
            "CREATE VIEW v AS SELECT * FROM persons",
        ]
        for (number, sql) in additions.enumerated() {
            _ = try folder.copyOfSample(1, name: "\(number).db")
            try folder.change("\(number).db", sql)
            try await expectRefused(folder.file("\(number).db"), "notPeopleFace")
        }
    }

    @Test func failureWhileReplacingKeepsTheDataAndCanBeRetried() async throws {
        try await database.queue.write { db in
            try db.execute(sql: """
                CREATE TRIGGER fail BEFORE INSERT ON persons WHEN NEW.name = 'Wilson'
                BEGIN SELECT RAISE(ABORT, 'no'); END
                """)
        }
        try await expectRefused(Shared.database(version: 6), "failed")
        try await database.queue.write { try $0.execute(sql: "DROP TRIGGER fail") }
        try await database.importBackup(from: Shared.database(version: 6))
        #expect(try storedGroups(database) == Shared.expectedGroups(version: 6))
        #expect(try await database.queue.read { try Bool.fetchOne($0, sql: "PRAGMA foreign_keys") } == true)
    }

    // MARK: Export

    @Test func exportedFileIsCompleteWhileTheDatabaseIsOpen() async throws {
        try await database.importBackup(from: Shared.database(version: 6))
        let target = folder.file("backup.db")
        try Data("An older file".utf8).write(to: target)
        try await database.exportBackup(to: target)
        #expect(try folder.names() == ["app", "backup.db"])

        let other = try await AppDatabase.open(at: target)
        #expect(try storedGroups(other) == Shared.expectedGroups(version: 6))

        // The two databases are independent.
        try await other.queue.write { try $0.execute(sql: "DELETE FROM origin_groups") }
        #expect(try storedGroups(database) == Shared.expectedGroups(version: 6))
        try await database.exportBackup(to: folder.file("again.db"))
        try await database.importBackup(from: folder.file("again.db"))
        #expect(try storedGroups(database) == Shared.expectedGroups(version: 6))
    }

    @Test func failedExportKeepsTheOldFile() async throws {
        let missing = folder.file("missing/backup.db")
        #expect(
            await errorKind { () throws(DatabaseFileError) in try await database.exportBackup(to: missing) } == "failed")
        let own = folder.file("app/peopleface.db")
        #expect(
            await errorKind { () throws(DatabaseFileError) in try await database.exportBackup(to: own) } == "failed")
        #expect(try storedGroups(database) == current)
    }

    // MARK: The sample for Android

    /// `testdata/ios/backup.db` is what this app writes, and an Android test imports it. To write it again:
    ///
    ///     PEOPLEFACE_WRITE_SAMPLE=1 swift test --filter ForAndroidIsWhatThisAppWrites
    @Test func sampleForAndroidIsWhatThisAppWrites() async throws {
        let expected = try Shared.expectedGroups(version: Schema.version)
        let new = try await AppDatabase.open(at: folder.file("new.db"))
        try insert(expected, into: new)
        let exported = folder.file("backup.db")
        try await new.exportBackup(to: exported)

        if ProcessInfo.processInfo.environment["PEOPLEFACE_WRITE_SAMPLE"] == "1" {
            try FileManager.default.createDirectory(
                at: Shared.iosBackup.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contentsOf: exported).write(to: Shared.iosBackup)
        }
        #expect(try contentAndSchema(of: exported) == contentAndSchema(of: Shared.iosBackup))

        try await database.importBackup(from: Shared.iosBackup)
        #expect(try storedGroups(database) == expected)
    }
}
