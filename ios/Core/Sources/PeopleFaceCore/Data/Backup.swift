import Foundation
import GRDB

// Exports and imports everything, as one SQLite file that both apps can read.

extension AppDatabase {
    /// Writes all data to one complete file at `url`, replacing a file that is there. This database stays open
    /// and is not changed. After an error, a file that was at `url` is still there as it was.
    public func exportBackup(to url: URL) async throws(DatabaseFileError) {
        try await inBackground { [self] in try export(to: url) }
    }

    /// Replaces all data with that of the backup at `url`, which can be from this app or the Android app, and of
    /// any older version. The file itself is never changed. Sequences such as `groups()` go on with the new data.
    ///
    /// The backup is checked and migrated on a copy first, and then replaces everything in one transaction:
    /// after an error, all current data is still there.
    public func importBackup(from url: URL) async throws(DatabaseFileError) {
        try await inBackground { [self] in try `import`(from: url) }
    }

    private func export(to url: URL) throws {
        let files = FileManager.default
        guard url.resolvingSymlinksInPath() != URL(filePath: queue.path).resolvingSymlinksInPath() else {
            throw CocoaError(.fileWriteFileExists)
        }
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }

        // A folder on the same disk as the target, so the finished file only has to be moved there.
        let folder = try files.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
        defer { try? files.removeItem(at: folder) }
        let copy = folder.appending(path: AppDatabase.fileName)
        // Unlike a copy of the file, this leaves out the remains of deleted photos.
        try queue.vacuum(into: copy.path(percentEncoded: false))
        if files.fileExists(atPath: url.path(percentEncoded: false)) {
            _ = try files.replaceItemAt(url, withItemAt: copy)
        } else {
            try files.moveItem(at: copy, to: url)
        }
    }

    private func `import`(from url: URL) throws {
        let files = FileManager.default
        let folder = importFolder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? files.removeItem(at: folder)
            // This fails, as it should, while another import uses the folder.
            rmdir(importFolder.path(percentEncoded: false))
        }
        let copy = folder.appending(path: AppDatabase.fileName)
        try copyDatabaseFile(from: url, to: copy)
        try prepareImport(copy)
        try replaceContent(with: copy)
    }

    /// Copies the bytes of the file, if it starts like an SQLite file.
    private func copyDatabaseFile(from source: URL, to target: URL) throws {
        // Files chosen by the user may be outside the app, or not downloaded yet from a cloud drive.
        let isScoped = source.startAccessingSecurityScopedResource()
        defer { if isScoped { source.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var result = Result<Void, any Error>.success(())
        NSFileCoordinator().coordinate(readingItemAt: source, error: &coordinationError) { url in
            result = Result {
                // Opening something like a pipe could wait forever.
                let values = try url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey])
                guard values.isRegularFile == true else { throw DatabaseFileError.notPeopleFace }
                let input = try FileHandle(forReadingFrom: url)
                defer { try? input.close() }
                let header = Data("SQLite format 3\0".utf8)
                guard try input.read(upToCount: header.count) == header else {
                    throw DatabaseFileError.notPeopleFace
                }
                try header.write(to: target)
                let output = try FileHandle(forWritingTo: target)
                defer { try? output.close() }
                try output.seekToEnd()
                while let chunk = try autoreleasepool(invoking: { try input.read(upToCount: 1 << 20) }),
                      !chunk.isEmpty {
                    try output.write(contentsOf: chunk)
                }
            }
        }
        if let coordinationError { throw coordinationError }
        try result.get()
    }

    /// Checks the file at `url` and migrates it to the newest version. It comes from outside the app, so nothing
    /// in it is trusted.
    private func prepareImport(_ url: URL) throws {
        var configuration = Configuration()
        configuration.prepareDatabase { db in
            // SQLite's advice for files from others.
            try db.execute(sql: "PRAGMA trusted_schema = OFF")
            try db.execute(sql: "PRAGMA cell_size_check = ON")
        }
        let queue = try DatabaseQueue(path: url.path(percentEncoded: false), configuration: configuration)
        defer { try? queue.close() }
        try queue.writeWithoutTransaction { db in
            let tables = try Set(String.fetchAll(db, sql: "SELECT name FROM sqlite_master WHERE type = 'table'"))
            guard tables.isSuperset(of: ["origin_groups", "families", "persons", "photos"]) else {
                throw DatabaseFileError.notPeopleFace
            }
            let version = try Schema.version(of: db)
            if version > Schema.version { throw DatabaseFileError.newerVersion(version) }
            guard try String.fetchAll(db, sql: "PRAGMA integrity_check(1)") == ["ok"] else {
                throw DatabaseFileError.damaged
            }
            // The apps never make these, and they could run SQL of their own. ATTACH needs the same encoding.
            let hasOwnCode = try Bool.fetchOne(db, sql: """
                SELECT EXISTS (SELECT 1 FROM sqlite_master
                    WHERE type IN ('trigger', 'view') OR sql LIKE 'CREATE VIRTUAL%')
                """) ?? false
            guard try !hasOwnCode && String.fetchOne(db, sql: "PRAGMA encoding") == "UTF-8" else {
                throw DatabaseFileError.notPeopleFace
            }
            try db.execute(sql: "PRAGMA journal_mode = DELETE")
            try Migrations.run(db)
            try Schema.check(db)
            try checkRows(GroupRecord.self, of: "origin_groups", db)
            try checkRows(TagRecord.self, of: "tags", db)
            try checkRows(FamilyRecord.self, of: "families", db)
            try checkRows(PersonRecord.self, of: "persons", db)
            try checkRows(PhotoRecord.self, of: "photos", db)
        }
    }

    /// Throws if a row has a value of the wrong type, which SQLite allows, or one the app cannot read.
    private func checkRows<Record: FetchableRecord>(_: Record.Type, of table: String, _ db: Database) throws {
        let isWrong = try TableShape(of: table, in: db).columns.map { column in
            "typeof(`\(column.name)`) NOT IN ('\(column.type.lowercased())'\(column.notNull ? "" : ", 'null'"))"
        }
        let hasWrongType = try Bool.fetchOne(
            db, sql: "SELECT EXISTS (SELECT 1 FROM \(table) WHERE \(isWrong.joined(separator: " OR ")))")
        if hasWrongType ?? true { throw DatabaseFileError.damaged }

        let rows = try Record.fetchCursor(db, sql: "SELECT * FROM \(table)")
        while try autoreleasepool(invoking: { try rows.next() }) != nil {}
    }

    /// Replaces the rows of all tables with those of the checked database at `url`.
    ///
    /// Only rows are taken from the file: the tables stay those this app made. The connection stays the same too,
    /// so observations see the import as one ordinary change.
    private func replaceContent(with url: URL) throws {
        try queue.writeWithoutTransaction { db in
            try db.execute(sql: "ATTACH DATABASE ? AS imported", arguments: [url.path(percentEncoded: false)])
            defer { try? db.execute(sql: "DETACH DATABASE imported") }
            // While rows are replaced, some refer to rows that are not there yet.
            try db.execute(sql: "PRAGMA foreign_keys = OFF")
            defer { try? db.execute(sql: "PRAGMA foreign_keys = ON") }
            try db.inTransaction(.immediate) {
                for table in Schema.tables {
                    let columns = try db.columns(in: table, in: "main").map { "`\($0.name)`" }.joined(separator: ", ")
                    try db.execute(sql: "DELETE FROM main.\(table)")
                    try db.execute(sql: """
                        INSERT INTO main.\(table) (\(columns)) SELECT \(columns) FROM imported.\(table)
                        """)
                }
                return .commit
            }
        }
        // Removes what is left of the old photos from the file. The import is complete without it.
        try? queue.vacuum()
    }
}
