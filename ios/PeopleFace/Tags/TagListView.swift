import PeopleFaceCore
import SwiftUI

/// The tags of a group in a sheet of their own.
struct TagsSheet: View {
    let database: AppDatabase
    let groupId: Int64
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            TagListView(database: database, groupId: groupId)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                }
        }
    }
}

/// The tags of a group, to add, edit and delete them. It must be in a sheet, because it opens others itself.
struct TagListView: View {
    let database: AppDatabase
    let groupId: Int64

    private enum OpenForm: Identifiable {
        case new(color: Int32)
        case edit(TagRecord)

        var id: Int64? { if case .edit(let tag) = self { tag.id } else { nil } }
    }

    @State private var openForm: OpenForm?
    @State private var tagToDelete: TagRecord?
    @State private var isConfirmingDelete = false
    @State private var hasFailed = false

    var body: some View {
        ObservedContent(values: { database.tags(groupId: groupId) }) { tags in
            list(tags)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) { newTagButton(tags) }
                }
        }
        .navigationTitle("Tags")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $openForm) { form in
            switch form {
            case .new(let color): TagForm(database: database, groupId: groupId, tag: nil, newColor: color)
            case .edit(let tag): TagForm(database: database, groupId: groupId, tag: tag, newColor: tag.color)
            }
        }
        .deleteConfirmation(
            "Delete tag?", isPresented: $isConfirmingDelete,
            message: "The tag \"\(tagToDelete?.name ?? "")\" will be removed from all families that have it.",
            delete: deleteTag)
        .saveFailureAlert(isPresented: $hasFailed)
    }

    private func newTagButton(_ tags: [TagRecord]) -> some View {
        Button("New tag", systemImage: "plus") { openForm = .new(color: TagColor.next(after: tags)) }
    }

    @ViewBuilder private func list(_ tags: [TagRecord]) -> some View {
        if tags.isEmpty {
            MessageView(title: "No tags yet", systemImage: "tag") {
                Text("Tags are short colored labels you can put on the families of this group.")
                newTagButton(tags)
                    .buttonStyle(.borderedProminent)
                    .padding(.top)
            }
        } else {
            List(tags) { tag in
                Button { openForm = .edit(tag) } label: {
                    TagChip(tag)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .swipeActions(allowsFullSwipe: false) {
                    // Without the destructive role, which would remove the row before the user agrees.
                    Button("Delete", systemImage: "trash") {
                        tagToDelete = tag
                        isConfirmingDelete = true
                    }
                    .tint(.red)
                }
            }
        }
    }

    private func deleteTag() {
        guard let tagToDelete else { return }
        Task {
            do {
                try await database.deleteTag(tagToDelete.id)
            } catch {
                hasFailed = true
            }
        }
    }
}
