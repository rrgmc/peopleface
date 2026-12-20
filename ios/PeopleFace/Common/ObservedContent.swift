import SwiftUI

/// Shows the newest value of a sequence from the database: progress until the first one arrives, and a way to try
/// again after a problem.
struct ObservedContent<Value: Sendable, Content: View>: View {
    let values: () -> AsyncThrowingStream<Value, any Error>
    @ViewBuilder let content: (Value) -> Content

    @State private var value: Value?
    @State private var hasFailed = false
    @State private var attempt = 0

    var body: some View {
        Group {
            if hasFailed {
                MessageView(title: "Could not read your data", systemImage: "exclamationmark.triangle") {
                    Button("Try again") {
                        hasFailed = false
                        attempt += 1
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if let value {
                content(value)
            } else {
                ProgressView()
            }
        }
        .task(id: attempt) {
            do {
                for try await value in values() { self.value = value }
            } catch {
                hasFailed = true
            }
        }
    }
}

/// The same for the screen of one thing, which is closed when the thing is deleted.
struct ObservedDetail<Detail: Sendable, Content: View>: View {
    let route: Route
    let values: () -> AsyncThrowingStream<Detail?, any Error>
    @ViewBuilder let content: (Detail) -> Content
    @Environment(Navigation.self) private var navigation

    var body: some View {
        ObservedContent(values: values) { detail in
            if let detail {
                content(detail)
            } else {
                Color.clear.onAppear { navigation.close([route]) }
            }
        }
    }
}
