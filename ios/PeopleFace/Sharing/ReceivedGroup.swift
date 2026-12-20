import Foundation
import PeopleFaceCore
import UniformTypeIdentifiers

extension UTType {
    /// A group file, declared in `Info.plist`.
    static let peopleFaceGroup = UTType(exportedAs: "com.rrgmc.peopleface.group")
}

/// A group file from outside the app, copied at once because the permission to read it may not last. The copy is
/// deleted with this object. A view must not delete it: when one sheet follows another, the old view can already
/// have the new group when it disappears.
@MainActor
final class ReceivedGroup: Identifiable, Hashable {
    let id = UUID()
    private let copy: Task<Result<URL, GroupFileError>, Never>

    private static let folder = URL.temporaryDirectory.appending(path: "received", directoryHint: .isDirectory)

    init(_ source: URL) {
        let target = Self.folder.appending(path: "\(id.uuidString).\(GroupFile.fileExtension)")
        copy = Task {
            do throws(GroupFileError) {
                try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
                try await GroupFile.receive(source, as: target)
                Self.removeFromInbox(source)
                return .success(target)
            } catch {
                return .failure(error)
            }
        }
    }

    /// The copy, once it is complete.
    func url() async throws(GroupFileError) -> URL {
        try await copy.value.get()
    }

    nonisolated static func == (a: ReceivedGroup, b: ReceivedGroup) -> Bool { a === b }

    nonisolated func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }

    deinit {
        Task { [copy] in
            if let url = try? await copy.value.get() { try? FileManager.default.removeItem(at: url) }
        }
    }

    /// Removes what is left if the app was stopped while a group was shown. Call it before any file is received.
    static func removeAll() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// For some files iOS puts a copy into the app's own inbox, and leaves it to the app to delete that.
    private static func removeFromInbox(_ source: URL) {
        let inbox = URL.documentsDirectory.appending(path: "Inbox", directoryHint: .isDirectory)
        // Parts and not paths: one path may end with a slash and the other not.
        if source.deletingLastPathComponent().resolvingSymlinksInPath().pathComponents
            == inbox.resolvingSymlinksInPath().pathComponents
        {
            try? FileManager.default.removeItem(at: source)
        }
    }
}
