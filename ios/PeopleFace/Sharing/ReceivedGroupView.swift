import PeopleFaceCore
import SwiftUI

/// Shows what is in a received group, and adds it as a new group if the user agrees.
struct ReceivedGroupView: View {
    let database: AppDatabase
    let received: ReceivedGroup
    let navigation: Navigation
    @Environment(\.dismiss) private var dismiss

    private enum Content {
        case loading
        case preview(GroupPreview, URL)
        case failed(GroupFileError)
    }

    @State private var content = Content.loading
    @State private var isAdding = false

    var body: some View {
        NavigationStack {
            main
                .navigationTitle("Add shared group")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        if case .failed = content {
                            Button("Close") { dismiss() }
                        } else {
                            Button("Cancel") { dismiss() }
                                .disabled(isAdding)
                        }
                    }
                }
        }
        .presentationDetents([.fraction(0.7), .large])
        .interactiveDismissDisabled(isAdding)
        .task { await load() }
    }

    @ViewBuilder private var main: some View {
        switch content {
        case .loading:
            ProgressView()
        case .preview(let preview, let url):
            VStack(spacing: 0) {
                ScrollView {
                    GroupPreviewView(preview: preview)
                        .padding()
                }
                .scrollBounceBehavior(.basedOnSize)
                Button { add(url) } label: {
                    Group {
                        if isAdding { ProgressView() } else { Text("Add group") }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isAdding)
                .padding()
            }
        case .failed(let error):
            MessageView(title: "Could not add the group", systemImage: "exclamationmark.triangle") {
                Text(explanation(of: error))
            }
        }
    }

    private func load() async {
        do throws(GroupFileError) {
            let url = try await received.url()
            content = .preview(try await database.previewGroup(at: url), url)
        } catch {
            content = .failed(error)
        }
    }

    private func add(_ url: URL) {
        isAdding = true
        navigation.isSheetBusy = true
        Task {
            do throws(GroupFileError) {
                let id = try await database.addGroup(from: url)
                navigation.path = [.group(id)]
                dismiss()
            } catch {
                content = .failed(error)
            }
            isAdding = false
            navigation.isSheetBusy = false
        }
    }

    private func explanation(of error: GroupFileError) -> LocalizedStringKey {
        switch error {
        case .notAGroup:
            "This file is not a PeopleFace group, or it is damaged. To restore a backup, use Settings → Import database."
        case .newerVersion:
            "This group was shared from a newer version of PeopleFace. Update the app to add it."
        case .failed, .cannotBeSent:
            "Could not open this file."
        }
    }
}

private struct GroupPreviewView: View {
    let preview: GroupPreview

    var body: some View {
        VStack(spacing: 16) {
            GroupIcon(icon: preview.icon, baseSize: 64)
            VStack(spacing: 4) {
                Text(preview.name)
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: groupCounts(families: preview.familyCount, people: preview.personCount))
                    .foregroundStyle(.secondary)
            }
            if !preview.faces.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Array(preview.faces.enumerated()), id: \.offset) { _, face in
                        Avatar(thumb: face.thumb, role: face.role, size: 44)
                    }
                }
            }
            Text("It will be added as a new group. Your other groups stay as they are.")
            if preview.nameExists {
                Label(
                    "You already have a group with this name. This adds a second one.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .foregroundStyle(.red)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}
