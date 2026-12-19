import Foundation
import UniformTypeIdentifiers

/// A set that is being written. Finish or discard it; `PictureInbox.cleanUp()` deletes it if neither happens.
public struct NewPictureSet: Sendable {
    public enum Problem: Error {
        /// The file is not a picture that iOS can read.
        case notAPicture
        /// There are `PictureInbox.maxPictures` already.
        case full
    }

    let folder: URL
    let finished: URL

    /// Copies the picture at `source`, without decoding it. `position`, from 0, is its place in the set: the pictures
    /// may be added in any order. After an error, nothing of this picture is in the set.
    public func add(_ source: URL, at position: Int) throws {
        guard (0..<PictureInbox.maxPictures).contains(position) else { throw Problem.full }
        let source = source.resolvingSymlinksInPath()
        // Opening a pipe could wait forever, and a folder would be copied with all that is in it.
        guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        else { throw Problem.notAPicture }

        let files = FileManager.default
        let number = String(format: "%02d", position + 1)
        let copy = folder.appending(path: number, directoryHint: .notDirectory)
        do {
            try files.copyItem(at: source, to: copy)
            if PictureFile.type(of: copy) == nil { try PictureFile.unpackImageObject(at: copy) }
            // The name that the other app gave the file is not used, only what is in it.
            guard let type = PictureFile.type(of: copy) else { throw Problem.notAPicture }
            let name = type.preferredFilenameExtension.map { "\(number).\($0)" } ?? "\(number).image"
            try files.moveItem(at: copy, to: folder.appending(path: name, directoryHint: .notDirectory))
        } catch {
            try? files.removeItem(at: copy)
            throw error
        }
    }

    /// Makes the set visible to the app, in one step. Returns false, and deletes it, when it has no pictures.
    /// Throws when it was discarded.
    public func finish() throws -> Bool {
        let files = FileManager.default
        if try files.contentsOfDirectory(atPath: folder.path(percentEncoded: false)).isEmpty {
            discard()
            return false
        }
        try files.moveItem(at: folder, to: finished)
        return true
    }

    /// Deletes everything that was added. Does nothing after `finish()`.
    public func discard() {
        try? FileManager.default.removeItem(at: folder)
    }
}

extension Error {
    /// Whether this happened because the disk is full.
    public var isDiskFull: Bool {
        let error = self as NSError
        switch (error.domain, error.code) {
        case (NSCocoaErrorDomain, NSFileWriteOutOfSpaceError),
            (NSPOSIXErrorDomain, Int(ENOSPC)), (NSPOSIXErrorDomain, Int(EDQUOT)):
            return true
        default:
            return error.underlyingErrors.contains { $0.isDiskFull }
        }
    }
}
