import PeopleFaceCore
import SwiftUI

/// Chooses the tag of a family, or none, among the tags of its group.
struct ChooseTagView: View {
    let database: AppDatabase
    let familyId: Int64

    @State private var hasFailed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ObservedContent(values: { database.family(familyId) }) { content in
                if let family = content?.family {
                    ObservedContent(values: { database.tags(groupId: family.groupId) }) { list($0, of: family) }
                }
            }
            .navigationTitle("Tag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .saveFailureAlert(isPresented: $hasFailed)
    }

    private func list(_ tags: [TagRecord], of family: FamilyRecord) -> some View {
        List {
            Section {
                option(nil, of: family) { Text("No tag") }
                ForEach(tags) { tag in
                    option(tag.id, of: family) { TagChip(tag) }
                }
            } footer: {
                if tags.isEmpty { Text("Tags are short colored labels you can put on the families of this group.") }
            }
            Section {
                NavigationLink("Manage tags") {
                    TagListView(database: database, groupId: family.groupId)
                }
            }
        }
    }

    private func option(_ tagId: Int64?, of family: FamilyRecord, @ViewBuilder label: () -> some View) -> some View {
        let isSelected = family.tagId == tagId
        return Button { choose(tagId) } label: {
            HStack {
                label()
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .bold()
                        .foregroundStyle(.tint)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func choose(_ tagId: Int64?) {
        Task {
            do {
                try await database.setFamilyTag(familyId, tagId)
                dismiss()
            } catch {
                hasFailed = true
            }
        }
    }
}
