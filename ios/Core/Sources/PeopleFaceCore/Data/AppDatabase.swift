import Foundation
import GRDB

/// The values of a query over time, for one reader. iOS 17 has no `some AsyncSequence` with a type of error.
public typealias DatabaseValues<Value> = AsyncThrowingStream<Value, any Error>

/// All the data of the app: one SQLite file, which the Android app can open too.
///
/// Open it once, and use that one object everywhere. All its functions can be called from the main actor:
/// they do their work on other threads.
public final class AppDatabase: Sendable {
    /// The usual name of the file, the same as on Android.
    public static let fileName = "peopleface.db"

    let queue: DatabaseQueue
    /// Holds the copy of a file while it is imported.
    let importFolder: URL

    /// Opens the database at `url`, or creates an empty one if there is no file. The folder is created too.
    /// A database of an older version is migrated. If opening fails, the file keeps its content.
    public static func open(at url: URL) async throws(DatabaseFileError) -> AppDatabase {
        try await inBackground { try AppDatabase(url: url) }
    }

    init(url: URL) throws {
        importFolder = url.deletingLastPathComponent()
            .appending(path: url.lastPathComponent + "-import", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Left behind only if the app was stopped during an import.
        try? FileManager.default.removeItem(at: importFolder)

        var configuration = Configuration()
        configuration.foreignKeysEnabled = true
        configuration.prepareDatabase { db in
            // No -wal or -shm files beside it, as on Android: the one file is always complete.
            try db.execute(sql: "PRAGMA journal_mode = TRUNCATE")
        }
        queue = try DatabaseQueue(path: url.path(percentEncoded: false), configuration: configuration)
        try queue.writeWithoutTransaction { db in
            let version = try Schema.version(of: db)
            if version > Schema.version { throw DatabaseFileError.newerVersion(version) }
            if try version == 0 && Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sqlite_master") == 0 {
                try db.inTransaction(.immediate) {
                    try Schema.create(db)
                    return .commit
                }
            } else {
                try Migrations.run(db)
            }
        }
    }

    /// The groups sorted by name, with the number of families and people in each: first as they are now, and
    /// then again after every change, including an import. It ends when the task is cancelled.
    public func groups() -> DatabaseValues<[GroupWithCounts]> {
        observe(Queries.groups)
    }

    /// One group with its families, people and tags, like `groups()`. It is `nil` when there is no such group.
    public func group(_ id: Int64) -> DatabaseValues<GroupContent?> {
        observe { try GroupContent.fetch($0, id: id) }
    }

    /// One family with its people and tag, like `groups()`. It is `nil` when there is no such family.
    public func family(_ id: Int64) -> DatabaseValues<FamilyContent?> {
        observe { try FamilyContent.fetch($0, id: id) }
    }

    /// One person with the thumbnails of all their photos, like `groups()`. It is `nil` when there is no such
    /// person.
    public func person(_ id: Int64) -> DatabaseValues<PersonContent?> {
        observe { try PersonContent.fetch($0, id: id) }
    }

    /// The photo in full size, as a JPEG file.
    public func photoImage(_ id: Int64) async throws -> Data? {
        try await queue.read { try Queries.photoImage($0, id: id) }
    }

    /// The size of the file in bytes, as it is now.
    public var fileSize: Int64? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: queue.path)
        return (attributes?[.size] as? NSNumber)?.int64Value
    }

    /// Only the newest value matters to a screen, so older ones that were not read yet are dropped.
    func observe<Value: Sendable & Equatable>(
        _ fetch: @escaping @Sendable (Database) throws -> Value
    ) -> DatabaseValues<Value> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let observation = ValueObservation.tracking(fetch).removeDuplicates().start(
                in: queue, scheduling: .task,
                onError: { continuation.finish(throwing: $0) }, onChange: { continuation.yield($0) })
            continuation.onTermination = { _ in observation.cancel() }
        }
    }
}

/// Runs work that blocks, such as reading files, on a thread where that is allowed.
func inBackground<Value: Sendable>(
    _ work: @escaping @Sendable () throws -> Value
) async throws(DatabaseFileError) -> Value {
    try await inBackground(mapError: { DatabaseFileError($0) }, work)
}

/// The same for work with errors of another type.
func inBackground<Value: Sendable, Failure: Error>(
    mapError: @escaping @Sendable (any Error) -> Failure,
    _ work: @escaping @Sendable () throws -> Value
) async throws(Failure) -> Value {
    let result = await withCheckedContinuation { continuation in
        DispatchQueue.global(qos: .userInitiated).async {
            continuation.resume(returning: Result(catching: work).mapError(mapError))
        }
    }
    return try result.get()
}
