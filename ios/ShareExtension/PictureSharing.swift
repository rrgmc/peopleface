import Foundation
import Observation
import PictureInbox
import UniformTypeIdentifiers
import os

/// Copies the pictures that another app shared into the inbox of the app.
///
/// iOS stops an extension that uses more than about 120 MB. So the pictures are copied as files, one after another, and
/// never decoded. Files cost almost no memory, and data costs about its size. Only a `UIImage` is decoded by iOS itself,
/// whichever way it is loaded: one of 12 megapixels takes about 50 MB, but one of 48 is too large for an extension.
@MainActor @Observable
final class PictureSharing {
    enum State: Equatable {
        /// Copying picture `number`, from 1, of `count`.
        case copying(number: Int, of: Int)
        /// The app can open `count` pictures. `failed` others could not be read, and `left` were more than allowed.
        case copied(count: Int, failed: Int, left: Int)
        /// None of the `count` pictures could be read.
        case unreadable(count: Int)
        /// The pictures could not be stored, and nothing of them was kept.
        case notSaved(isDiskFull: Bool)
    }

    private(set) var state: State
    private let inbox: PictureInbox?
    private let pictures: [NSItemProvider]
    private let left: Int
    private var new: NewPictureSet?
    private var isCancelled = false
    private var loading: Progress?
    private let log = Logger(subsystem: "com.rrgmc.peopleface.share", category: "sharing")

    /// - Parameters:
    ///   - inbox: Nil when this build has no App Group.
    ///   - attachments: What was shared. Anything besides pictures, such as the text of a message, is left out.
    init(inbox: PictureInbox?, attachments: [NSItemProvider]) {
        self.inbox = inbox
        let all = attachments.filter { !$0.pictureTypes.isEmpty }
        pictures = Array(all.prefix(PictureInbox.maxPictures))
        left = all.count - pictures.count
        state = .copying(number: 1, of: pictures.count)
    }

    /// Copies all pictures. The app sees them only when this is done.
    func copy() async {
        guard let inbox else {
            log.error("This build has no App Group")
            state = .notSaved(isDiskFull: false)
            return
        }
        inbox.cleanUp()
        do {
            let new = try inbox.newSet()
            self.new = new
            var failed = 0
            for (position, picture) in pictures.enumerated() {
                state = .copying(number: position + 1, of: pictures.count)
                do {
                    try await copy(picture, to: new, at: position)
                } catch {
                    if isCancelled { return new.discard() }
                    log.error("Cannot copy picture \(position + 1): \(error)")
                    if error.isDiskFull || inbox.isDiskAlmostFull { throw CocoaError(.fileWriteOutOfSpace) }
                    failed += 1
                }
                if isCancelled { return new.discard() }
            }
            // Nothing can cancel between the check above and this.
            state = try new.finish()
                ? .copied(count: pictures.count - failed, failed: failed, left: left) : .unreadable(count: failed)
        } catch {
            log.error("Cannot store the pictures: \(error)")
            new?.discard()
            if !isCancelled { state = .notSaved(isDiskFull: error.isDiskFull) }
        }
    }

    /// Stops copying and deletes what was copied. Does nothing when `copy()` is done.
    func cancel() {
        isCancelled = true
        loading?.cancel()
        new?.discard()
    }

    /// An app can offer a picture in several formats. The first one that works is taken.
    private func copy(_ picture: NSItemProvider, to new: NewPictureSet, at position: Int) async throws {
        var problem: any Error = NewPictureSet.Problem.notAPicture
        for type in picture.pictureTypes where !isCancelled {
            do {
                return try await copy(picture, as: type, to: new, at: position)
            } catch where !error.isDiskFull {
                problem = error
            }
        }
        throw problem
    }

    /// iOS gives a file for everything, also when the app handed over data or a `UIImage`.
    private func copy(
        _ picture: NSItemProvider, as type: String, to new: NewPictureSet, at position: Int
    ) async throws {
        defer { loading = nil }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            loading = picture.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                // The file is deleted when this returns.
                continuation.resume(with: Result {
                    guard let url else { throw error ?? NewPictureSet.Problem.notAPicture }
                    try new.add(url, at: position)
                })
            }
        }
    }
}

extension NSItemProvider {
    /// The formats in which this can give a picture, best first.
    fileprivate var pictureTypes: [String] {
        registeredTypeIdentifiers.filter { UTType($0)?.conforms(to: .image) == true }
    }
}
