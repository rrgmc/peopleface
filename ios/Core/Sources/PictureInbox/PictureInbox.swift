import Foundation

/// Pictures shared from other apps, on their way from the share extension to the app.
///
/// The pictures that were shared together are a set: a folder of files. The extension writes a set in a place that
/// `sets()` does not look at, and moves it in one step when it is complete. So the app never sees half a set, even
/// when the extension is stopped in the middle.
public struct PictureInbox: Sendable {
    /// How many pictures can be shared at once, as on Android.
    public static let maxPictures = 10
    /// The folder that the app and its share extension both can open. It is in the entitlements of both.
    public static let appGroup = "group.com.rrgmc.peopleface"
    /// A set that is still being written after this time was abandoned: its extension was stopped.
    static let maxWritingAge: TimeInterval = 24 * 60 * 60
    /// A complete set that the app did not take over in this time is deleted.
    static let maxAge: TimeInterval = 7 * 24 * 60 * 60

    private let folder: URL
    private var complete: URL { folder.appending(path: "complete", directoryHint: .isDirectory) }
    private var writing: URL { folder.appending(path: "writing", directoryHint: .isDirectory) }

    /// - Parameter container: A folder that the app and the extension both can open.
    public init(container: URL) {
        folder = container.appending(path: "shared-pictures", directoryHint: .isDirectory)
    }

    /// The inbox in the App Group, or nil when this build was signed without the App Group.
    public static func inAppGroup() -> PictureInbox? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup).map(PictureInbox.init)
    }

    // MARK: Writing, in the extension

    /// Whether there is too little space left for a picture or two. When iOS cannot hand over a picture because the disk
    /// is full, its error does not say so.
    public var isDiskAlmostFull: Bool {
        var folder = folder.deletingLastPathComponent()
        folder.removeAllCachedResourceValues()
        guard let free = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
        else { return false }
        return free < 50_000_000
    }

    /// Starts a set. Nothing of it is in `sets()` before `NewPictureSet.finish()`.
    public func newSet() throws -> NewPictureSet {
        try newSet(at: .now)
    }

    func newSet(at date: Date) throws -> NewPictureSet {
        let files = FileManager.default
        try files.createDirectory(at: complete, withIntermediateDirectories: true)
        var excluded = URLResourceValues()
        excluded.isExcludedFromBackup = true
        var folder = folder
        try folder.setResourceValues(excluded)

        let id = PictureSet.ID(date: date)
        let new = writing.appending(path: id.name, directoryHint: .isDirectory)
        try files.createDirectory(at: new, withIntermediateDirectories: true)
        return NewPictureSet(
            folder: new, finished: complete.appending(path: id.name, directoryHint: .isDirectory))
    }

    // MARK: Reading, in the app

    /// The complete sets, oldest first.
    public func sets() -> [PictureSet] {
        contents(of: complete).compactMap { url in
            guard let id = PictureSet.ID(name: url.lastPathComponent) else { return nil }
            let pictures = contents(of: url).sorted { $0.lastPathComponent < $1.lastPathComponent }
            return pictures.isEmpty ? nil : PictureSet(id: id, pictures: pictures)
        }
        .sorted { ($0.id.milliseconds, $0.id.name) < ($1.id.milliseconds, $1.id.name) }
    }

    /// Moves a set out of the inbox, and returns its pictures in the same order. They are files directly in `target`.
    /// From then on they belong to the caller, who also deletes them.
    /// Throws when the set is not in the inbox any more.
    public func take(_ set: PictureSet, into target: URL) throws -> [URL] {
        let files = FileManager.default
        try files.createDirectory(at: target, withIntermediateDirectories: true)
        // First all at once, so the inbox never has a part of a set.
        let taken = target.appending(path: set.id.name, directoryHint: .isDirectory)
        try files.moveItem(at: complete.appending(path: set.id.name, directoryHint: .isDirectory), to: taken)
        defer { try? files.removeItem(at: taken) }
        return try set.pictures.map { picture in
            let name = picture.lastPathComponent
            let file = target.appending(path: "\(set.id.name)_\(name)", directoryHint: .notDirectory)
            try files.moveItem(at: taken.appending(path: name, directoryHint: .notDirectory), to: file)
            return file
        }
    }

    /// Deletes a set that is not wanted. Does nothing when it is not in the inbox any more.
    public func delete(_ set: PictureSet) {
        try? FileManager.default.removeItem(at: complete.appending(path: set.id.name, directoryHint: .isDirectory))
    }

    // MARK: Cleaning up, in both

    /// Deletes sets that were never completed, and complete ones that the app did not take over for a week.
    public func cleanUp() {
        cleanUp(at: .now)
    }

    func cleanUp(at now: Date) {
        for (parent, maxAge) in [(writing, Self.maxWritingAge), (complete, Self.maxAge)] {
            for url in contents(of: parent) {
                // A date far in the future comes from a clock that was set back since, and would never get old.
                if let id = PictureSet.ID(name: url.lastPathComponent), abs(now.timeIntervalSince(id.date)) <= maxAge {
                    continue
                }
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    private func contents(of folder: URL) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        return names.map { folder.appending(path: $0) }
    }
}

/// Pictures that were shared together, 1 to `PictureInbox.maxPictures` of them.
public struct PictureSet: Identifiable, Hashable, Sendable {
    /// When the set was shared, and something to tell it from others of that moment. Also the name of its folder.
    public struct ID: Hashable, Sendable {
        let milliseconds: Int64
        let name: String

        var date: Date { Date(timeIntervalSince1970: Double(milliseconds) / 1000) }

        init(date: Date) {
            milliseconds = Int64(date.timeIntervalSince1970 * 1000)
            name = "\(milliseconds)_\(UUID().uuidString)"
        }

        init?(name: String) {
            let parts = name.split(separator: "_", omittingEmptySubsequences: false)
            guard parts.count == 2, let milliseconds = Int64(parts[0]), UUID(uuidString: String(parts[1])) != nil
            else { return nil }
            self.milliseconds = milliseconds
            self.name = name
        }
    }

    public let id: ID
    /// The files, in the order in which they were shared. Nothing has checked that they can be opened as pictures.
    public let pictures: [URL]
}
