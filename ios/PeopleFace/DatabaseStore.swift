import Foundation
import Observation
import PeopleFaceCore

/// Opens the database when the app starts, and holds it for all screens.
@MainActor @Observable
final class DatabaseStore {
    enum State {
        case loading
        case ready(AppDatabase)
        case failed(DatabaseFileError)
    }

    private(set) var state = State.loading
    private var isOpening = false

    /// Opens the database, unless it is open or being opened. After a failure this tries again. The file is
    /// never deleted or replaced here: it may hold the only copy of the user's data.
    func open() async {
        if case .ready = state { return }
        if isOpening { return }
        isOpening = true
        defer { isOpening = false }
        state = .loading
        // Application Support is part of the phone's own backup, as the database is on Android.
        let url = URL.applicationSupportDirectory.appending(path: AppDatabase.fileName)
        do throws(DatabaseFileError) {
            state = .ready(try await AppDatabase.open(at: url))
        } catch {
            state = .failed(error)
        }
    }
}
