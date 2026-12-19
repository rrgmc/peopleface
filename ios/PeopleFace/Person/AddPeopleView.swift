import PeopleFaceCore
import SwiftUI

/// Adds several people at once: to a family, as a new family, or each one on their own.
struct AddPeopleView: View {
    let database: AppDatabase
    let navigation: Navigation

    @State private var form: PeopleForm
    @FocusState private var focusedRow: PeopleForm.Row.ID?

    init(database: AppDatabase, navigation: Navigation, target: PeopleForm.Target) {
        self.database = database
        self.navigation = navigation
        _form = State(initialValue: PeopleForm(target))
    }

    var body: some View {
        EditSheet(title: title, hasChanges: form.hasChanges, canSave: form.canSave, save: save) {
            if case .newFamily = form.target {
                TextField("Family name (optional)", text: $form.familyName)
                    .nameInput()
                    .submitLabel(.next)
                    .onSubmit { focusedRow = form.rows.first?.id }
            }
            Section {
                ForEach($form.rows) { $row in
                    PersonRowFields(row: $row) { focusRow(after: row.id) }
                        .focused($focusedRow, equals: row.id)
                }
                .onDelete { form.rows.remove(atOffsets: $0) }
            } footer: {
                Text(hint)
            }
        }
    }

    private var title: LocalizedStringKey {
        switch form.target {
        case .newFamily: "New family"
        case .family: "Add people"
        case .individuals: "Add individuals"
        }
    }

    private var hint: LocalizedStringKey {
        if case .individuals = form.target {
            "Each name is added to this group as a person on their own. Empty rows are ignored."
        } else {
            """
            Fill in the names you know; tap ? to keep a name like "Dad" as a placeholder until you learn the real \
            one. Empty rows are ignored.
            """
        }
    }

    private func focusRow(after id: PeopleForm.Row.ID) {
        guard let position = form.rows.firstIndex(where: { $0.id == id }) else { return }
        focusedRow = form.rows.dropFirst(position + 1).first?.id
    }

    private func save() async throws {
        if let familyId = try await database.add(form) { navigation.path.append(.family(familyId)) }
    }
}

/// The role, the name, and whether that is a placeholder.
private struct PersonRowFields: View {
    @Binding var row: PeopleForm.Row
    let goToNextRow: () -> Void

    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .caption) private var roleWidth = 52

    var body: some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            // One tap changes it, which is quick when adding many people.
            Button { row.role = row.role == .adult ? .child : .adult } label: {
                VStack(spacing: 2) {
                    Avatar(thumb: nil, role: row.role, size: 36)
                    Text(row.role.label)
                        .font(.caption)
                        .lineLimit(1)
                }
                .frame(minWidth: roleWidth)
            }
            TextField("Name", text: $row.name)
                .nameInput()
                .italic(row.isPlaceholder)
                .submitLabel(.next)
                .onSubmit(goToNextRow)
            Toggle(isOn: $row.isPlaceholder) {
                Image(systemName: "questionmark")
                    .frame(minWidth: 24, minHeight: 32)
            }
            .toggleStyle(.button)
            .tint(row.isPlaceholder ? .accentColor : .secondary)
            .accessibilityLabel(Text("Placeholder name (real name unknown)"))
        }
        .buttonStyle(.borderless) // Otherwise a tap anywhere in the row presses all its buttons.
    }
}
