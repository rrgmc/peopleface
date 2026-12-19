import PeopleFaceCore
import SwiftUI

/// One family, with its people.
struct FamilyView: View {
    let database: AppDatabase
    let familyId: Int64

    var body: some View {
        ObservedDetail(values: { database.family(familyId) }) { content in
            List {
                if !content.family.notes.isBlank {
                    Section { Text(content.family.notes) }
                }
                if content.members.isEmpty {
                    Text("\(0) people")
                        .foregroundStyle(.secondary)
                }
                Section {
                    ForEach(content.members) { row in
                        NavigationLink(value: Route.person(row.id)) { PersonListRow(row: row) }
                    }
                }
            }
            .navigationTitle(content.displayTitle)
            .toolbar {
                ToolbarItem(placement: .principal) { title(content) }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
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
