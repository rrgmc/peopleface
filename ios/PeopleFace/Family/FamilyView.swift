import PeopleFaceCore
import SwiftUI

/// One family, with its people.
struct FamilyView: View {
    let database: AppDatabase
    let familyId: Int64

    @State private var isConfirmingDelete = false
    @Environment(Navigation.self) private var navigation

    var body: some View {
        ObservedDetail(route: .family(familyId), values: { database.family(familyId) }) { content in
            let children = content.members.filter { $0.person.role == .child }
            List {
                if !content.family.notes.isBlank {
                    Section { Text(content.family.notes) }
                }
                if content.members.isEmpty {
                    Text("Add the people of this family: adults and children.")
                        .foregroundStyle(.secondary)
                }
                Section {
                    ForEach(content.members.filter { $0.person.role == .adult }) { personLink($0) }
                    ReorderableRows(items: children) { order in
                        await navigation.save { try await database.reorderPeople(order) }
                    } row: {
                        personLink($0)
                    }
                }
            }
            .navigationTitle(content.displayTitle)
            .toolbar {
                ToolbarItem(placement: .principal) { title(content) }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !content.members.isEmpty {
                        PhotoSourceMenu(use: .family(familyId)) { Label("Faces from a photo", systemImage: "camera") }
                    }
                    Button("Add people", systemImage: "person.badge.plus") {
                        let adults = content.members.count - children.count
                        navigation.sheet = .addPeople(.family(familyId, adults: adults))
                    }
                    menu(content)
                }
            }
            .deleteConfirmation(
                "Delete family?", isPresented: $isConfirmingDelete,
                message: "\"\(content.displayTitle)\" and all its people and photos will be deleted."
            ) {
                Task {
                    if await navigation.save({ try await database.deleteFamily(familyId) }) {
                        navigation.close([.family(familyId)] + content.members.map { .person($0.id) })
                    }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func menu(_ content: FamilyContent) -> some View {
        Menu("More options", systemImage: "ellipsis") {
            Button("Tag", systemImage: "tag") { navigation.sheet = .chooseTag(familyId: familyId) }
            Section {
                Button("Edit", systemImage: "pencil") { navigation.sheet = .editFamily(content.family) }
                Button("Delete", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
            }
        }
    }

    private func personLink(_ row: PersonRow) -> some View {
        NavigationLink(value: Route.person(row.id)) { PersonListRow(row: row) }
    }

    private func title(_ content: FamilyContent) -> some View {
        HStack(spacing: 8) {
            Text(content.displayTitle)
                .font(.headline)
                .lineLimit(1)
            if let tag = content.tag {
                TagChip(tag)
                    .layoutPriority(1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct PersonListRow: View {
    let row: PersonRow
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(spacing: 16) {
            Avatar(thumb: row.thumb, role: row.person.role, size: 80)
            VStack(alignment: .leading, spacing: 2) {
                PersonName(person: row.person)
                    .accessibilityLabel(Text(row.person.name)) // The details say whether it is a placeholder.
                Text(verbatim: details)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(textSize.isAccessibilitySize ? 4 : 2)
            }
        }
    }

    private var details: String {
        joined(
            row.person.role.label, row.person.isPlaceholder ? String(localized: "Placeholder name") : "",
            row.person.notes)
    }
}
