import SwiftUI

@main
struct PeopleFaceApp: App {
    @State private var store = DatabaseStore()
    @State private var navigation = Navigation()

    init() {
        ReceivedGroup.removeAll()
        TemporaryPictures.removeAll()
    }

    var body: some Scene {
        WindowGroup {
            RootView(store: store, navigation: navigation)
        }
    }
}
