import Foundation
import PeopleFaceCore

/// A copy of the database, made to be shared and then deleted.
struct ExportFile: Identifiable {
    let url: URL
    var id: URL { url }

    private static let folder = URL.temporaryDirectory.appending(path: "export", directoryHint: .isDirectory)

    /// Writes all data to a temporary file with the same name as on Android: `peopleface-yyyyMMdd-HHmm.db`.
    static func make(from database: AppDatabase) async throws -> ExportFile {
        let ownFolder = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: ownFolder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmm"
        let file = ExportFile(url: ownFolder.appending(path: "peopleface-\(formatter.string(from: .now)).db"))
        do {
            try await database.exportBackup(to: file.url)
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
