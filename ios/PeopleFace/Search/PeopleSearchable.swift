import PeopleFaceCore
import SwiftUI

extension View {
    /// Adds a field that searches the people of all groups. While something is typed, the people found replace this
    /// view.
    func peopleSearchable(_ database: AppDatabase) -> some View {
        modifier(PeopleSearchable(database: database))
    }
}

private struct PeopleSearchable: ViewModifier {
    let database: AppDatabase
    @State private var query = ""

    func body(content: Content) -> some View {
        Group {
            if query.isBlank {
                content
            } else {
                ObservedContent(values: { database.peopleSearch() }) { results($0.matching(query)) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .searchable(text: $query, prompt: "Name, family, group, notes…")
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
    }

    @ViewBuilder private func results(_ people: [PeopleSearch.Entry]) -> some View {
        if people.isEmpty {
            MessageView(title: "Nobody found.", systemImage: "magnifyingglass") {}
        } else {
            List(people) { entry in
                NavigationLink(value: Route.person(entry.id)) { PersonResult(entry: entry) }
            }
            .listStyle(.plain)
        }
    }
}

private struct PersonResult: View {
    let entry: PeopleSearch.Entry
    @ScaledMetric private var pictureSize = 40.0

    var body: some View {
        let row = entry.row
        HStack(spacing: 16) {
            Avatar(thumb: row.thumb, role: row.person.role, size: pictureSize)
            VStack(alignment: .leading, spacing: 2) {
                PersonName(person: row.person)
                Text(verbatim: joined(row.person.role.label, entry.familyLabel, row.groupName))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
