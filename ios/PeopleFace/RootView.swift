import PeopleFaceCore
import SwiftUI

/// The groups, once the database is open. Until then, the progress or the problem.
struct RootView: View {
    let store: DatabaseStore
    let navigation: Navigation

    var body: some View {
        Group {
            switch store.state {
            case .loading:
                ProgressView()
            case .ready(let database):
                GroupListView(database: database, navigation: navigation)
            case .failed(let error):
                DatabaseErrorView(error: error) {
                    Task { await store.open() }
                }
            }
        }
        // A group file opened from another app, also when that starts the app.
        .onOpenURL { url in
            if url.isFileURL { navigation.receive(url) }
        }
        .task {
            ExportFile.removeAll()
            await store.open()
        }
    }
}

/// Explains why the data cannot be shown. It offers nothing that could lose the data.
struct DatabaseErrorView: View {
    let error: DatabaseFileError
    let retry: () -> Void

    var body: some View {
        MessageView(title: "Could not open your data", systemImage: "exclamationmark.triangle") {
            Text(explanation)
            Text("Nothing was deleted: the database file is still on this phone.")
            Button("Try again", action: retry)
                .buttonStyle(.borderedProminent)
                .padding(.top)
        }
    }

    private var explanation: LocalizedStringKey {
        switch error {
        case .newerVersion:
            "Your data was saved by a newer version of PeopleFace. Update the app to open it."
        case .notPeopleFace, .damaged:
            "The database file is damaged."
        case .failed:
            "The database file could not be read. Check that this phone has free space, then try again."
        }
    }
}
