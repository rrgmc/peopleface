import PeopleFaceCore
import SwiftUI

/// Edits a person.
struct PersonForm: View {
    let database: AppDatabase
    let person: PersonRecord

    @State private var name: String
    @State private var role: Role
    @State private var notes: String
    @State private var isPlaceholder: Bool

    init(database: AppDatabase, person: PersonRecord) {
        self.database = database
        self.person = person
        _name = State(initialValue: person.name)
        _role = State(initialValue: person.role)
        _notes = State(initialValue: person.notes)
        _isPlaceholder = State(initialValue: person.isPlaceholder)
    }

    var body: some View {
        EditSheet(title: "Edit person", hasChanges: hasChanges, canSave: !name.isBlank, save: save) {
            Section {
                TextField("Name", text: $name)
                    .nameInput()
                Toggle("Placeholder name (real name unknown)", isOn: $isPlaceholder)
            }
            Section {
                Picker(selection: $role) {
                    Text(Role.adult.label).tag(Role.adult)
                    Text(Role.child.label).tag(Role.child)
                } label: {
                    Text(verbatim: "\(Role.adult.label) / \(Role.child.label)")
                }
                .pickerStyle(.segmented)
            }
            NotesSection(notes: $notes)
        }
    }

    private var hasChanges: Bool {
        name != person.name || role != person.role || notes != person.notes || isPlaceholder != person.isPlaceholder
    }

    private func save() async throws {
        try await database.updatePerson(
            person.id, name: name, role: role, notes: notes, isPlaceholder: isPlaceholder)
    }
}
