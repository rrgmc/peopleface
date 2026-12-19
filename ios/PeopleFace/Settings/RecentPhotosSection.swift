import PeopleFaceCore
import SwiftUI

/// The part of the settings to delete the recent photos.
struct RecentPhotosSection: View {
    @State private var count = RecentPhotos().list().count
    @State private var isCleared = false
    @State private var hasFailed = false

    var body: some View {
        Section {
            Button(action: clear) {
                // A disabled button in a form turns black instead of gray.
                Label("Clear recent photos (\(count))", systemImage: "trash")
                    .foregroundStyle(count > 0 ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            }
            .disabled(count == 0)
        } header: {
            Text("Recent photos")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text("""
                    The last 10 photos you cut faces from are kept on this phone so you can open them again. They \
                    are not part of the database or its backup.
                    """)
                if isCleared {
                    Label("Recent photos cleared.", systemImage: "checkmark.circle")
                }
            }
        }
        .saveFailureAlert(isPresented: $hasFailed)
    }

    private func clear() {
        do {
            try RecentPhotos().clear()
            isCleared = true
            AccessibilityNotification.Announcement(String(localized: "Recent photos cleared.")).post()
        } catch {
            hasFailed = true
        }
        count = RecentPhotos().list().count
    }
}
