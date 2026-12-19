import Foundation

/// The last pictures that faces were cut from, so the same group photo can be opened again.
///
/// They are smaller JPEG copies in a folder of the app. The folder is not in the database, and is left out of
/// the backup of the phone.
public struct RecentPhotos: Sendable {
    public static let maxCount = 10
    private static let prefix = "recent_"

    private let folder: URL

    public init(folder: URL = .applicationSupportDirectory.appending(path: "recent", directoryHint: .isDirectory)) {
        self.folder = folder
    }

    /// The files, newest first.
    public func list() -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        return names.filter { $0.hasPrefix(Self.prefix) }
            .map { name in
                let url = folder.appending(path: name, directoryHint: .notDirectory)
                let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                return (url: url, date: date ?? .distantPast)
            }
            .sorted { $0.date > $1.date }
            .map(\.url)
    }

    /// Whether `url` is one of these files, and not a new picture.
    public func contains(_ url: URL) -> Bool {
        url.lastPathComponent.hasPrefix(Self.prefix)
            && url.deletingLastPathComponent().resolvingSymlinksInPath().pathComponents
                == folder.resolvingSymlinksInPath().pathComponents
    }

    /// Stores a copy of `picture`, and deletes the oldest files beyond `maxCount`.
    public func add(_ picture: SourcePicture) async throws -> URL {
        try Task.checkCancellation()
        let data = try picture.jpeg(quality: 0.9)
        try Task.checkCancellation()

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var excluded = URLResourceValues()
        excluded.isExcludedFromBackup = true
        var folder = folder
        try folder.setResourceValues(excluded)

        let milliseconds = Int64(Date.now.timeIntervalSince1970 * 1000)
        let url = folder.appending(path: "\(Self.prefix)\(milliseconds)_\(UUID().uuidString).jpg")
        try data.write(to: url, options: .atomic)
        // The new file always stays, even if the clock was set back and the others look newer.
        for old in list().filter({ $0.lastPathComponent != url.lastPathComponent }).dropFirst(Self.maxCount - 1) {
            try? FileManager.default.removeItem(at: old)
        }
        return url
    }

    /// Moves a file to the top of the list, when it is used again.
    public func touch(_ url: URL) {
        try? FileManager.default.setAttributes(
            [.modificationDate: Date.now], ofItemAtPath: url.path(percentEncoded: false))
    }

    /// Deletes all of them.
    public func clear() throws {
        for url in list() { try FileManager.default.removeItem(at: url) }
    }
}
