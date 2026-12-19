import PeopleFaceCore
import PictureInbox
import SwiftUI

/// Asks which group the pictures from another app are for, and then opens the crop screen with them.
struct SharedPicturesView: View {
    let database: AppDatabase
    let pictures: PictureSet
    let navigation: Navigation

    @State private var hasFailed = false

    var body: some View {
        NavigationStack {
            ObservedContent(values: { database.groups() }) { groups in
                if groups.isEmpty {
                    MessageView(title: "No groups yet", systemImage: "person.3") {
                        Text("Create a group first, then share the photo again.")
                    }
                } else {
                    list(groups)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: cancel)
                }
            }
        }
        .presentationDetents([.medium, .large])
        // Cancel deletes the pictures, which a swipe should not do.
        .interactiveDismissDisabled()
        .alert("Could not open these images.", isPresented: $hasFailed) {
            // If they are still in the inbox, the app asks again the next time it becomes active.
            Button("OK") { navigation.sheet = nil }
        }
    }

    private func list(_ groups: [GroupWithCounts]) -> some View {
        List {
            Section {
                ForEach(groups) { item in
                    Button { choose(item.id) } label: {
                        GroupRow(item: item)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                VStack(alignment: .leading, spacing: 12) {
                    // Shows which pictures these are, when others were shared before or after them.
                    tiles
                    Text("Add faces to which group?")
                        .font(.title3.bold())
                        .foregroundStyle(Color.primary)
                        .accessibilityAddTraits(.isHeader)
                }
                .textCase(nil)
                .padding(.bottom, 8)
            }
        }
    }

    private var tiles: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(pictures.pictures, id: \.self) { PictureTile(url: $0).frame(width: 64) }
            }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .accessibilityElement()
        .accessibilityLabel(Text("Photos (\(pictures.pictures.count))"))
    }

    /// Whether the question is still open: a second tap can come while the sheet is closing.
    private var isOpen: Bool { navigation.sheet == .sharedPictures(pictures) }

    private func choose(_ groupId: Int64) {
        guard isOpen else { return }
        do {
            let files = try TemporaryPictures.take(pictures)
            navigation.open(.crop(CropRequest(pictures: files.map { .file($0) }, use: .group(groupId))))
        } catch {
            hasFailed = true
        }
    }

    private func cancel() {
        guard isOpen else { return }
        PictureInbox.inAppGroup()?.delete(pictures)
        navigation.sheet = nil
    }
}
