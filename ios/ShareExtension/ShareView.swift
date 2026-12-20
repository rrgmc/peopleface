import PictureInbox
import SwiftUI

/// The progress of `PictureSharing`, and then what to do next. An extension cannot open its app, so it says so.
struct ShareView: View {
    let sharing: PictureSharing
    let close: () -> Void

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 12) { content }
                    .multilineTextAlignment(.center)
                    .padding(32)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color(.systemBackground))
    }

    @ViewBuilder private var content: some View {
        switch sharing.state {
        case .copying(let number, let count):
            ProgressView()
                .controlSize(.large)
            if count > 1 { Text("Photo \(number) of \(count)") }
            Button("Cancel", role: .cancel, action: close)
                .padding(.top)
        case .copied(let count, let failed, let left):
            title("Open PeopleFace to continue", systemImage: "checkmark.circle")
            Text("\(count) photos copied.")
            if left > 0 {
                Text("You can share up to \(PictureInbox.maxPictures) photos at once. The others were left out.")
            }
            if failed > 0 { Text("\(failed) photos could not be opened.") }
            closeButton
        case .unreadable(let count):
            title(
                count > 1 ? "Could not open these images." : "Could not open this image.",
                systemImage: "exclamationmark.triangle")
            closeButton
        case .notSaved(let isDiskFull):
            title("Could not copy the photos", systemImage: "exclamationmark.triangle")
            if isDiskFull { Text("Check that this phone has free space, then try again.") }
            closeButton
        }
    }

    @ViewBuilder private func title(_ text: LocalizedStringKey, systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.largeTitle)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        Text(text)
            .font(.title2.bold())
            .accessibilityAddTraits(.isHeader)
    }

    private var closeButton: some View {
        Button("Close", action: close)
            .buttonStyle(.borderedProminent)
            .padding(.top)
    }
}
