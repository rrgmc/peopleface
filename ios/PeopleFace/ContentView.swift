import PeopleFaceCore
import SwiftUI

/// A placeholder first screen. It shows that the app starts and can use Core.
struct ContentView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("No groups yet", systemImage: "person.3")
            } description: {
                Text(verbatim: AppDatabase.fileName)
            }
            .navigationTitle(Text(verbatim: "PeopleFace"))
        }
    }
}

#Preview {
    ContentView()
}
