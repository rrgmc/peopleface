import Foundation

/// A temporary file, made to be shared and then deleted.
struct ShareFile: Identifiable {
    let url: URL
    var id: URL { url }

    private static let folder = URL.temporaryDirectory.appending(path: "share", directoryHint: .isDirectory)

    /// Makes a file with `write`. The other app sees its name.
    @MainActor static func make(named name: String, _ write: @MainActor (URL) async throws -> Void) async throws -> ShareFile {
        let ownFolder = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: ownFolder, withIntermediateDirectories: true)
        let file = ShareFile(url: ownFolder.appending(path: name, directoryHint: .notDirectory))
        do {
            try await write(file.url)
        } catch {
            file.remove()
            throw error
        }
        return file
    }

    func remove() {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    /// Removes what is left if the app was stopped while a file was being shared.
    static func removeAll() {
        try? FileManager.default.removeItem(at: folder)
    }
}
