import SwiftUI

@main
struct PeopleFaceApp: App {
    @State private var store = DatabaseStore()

    var body: some Scene {
        WindowGroup {
            RootView(store: store)
        }
    }
}
