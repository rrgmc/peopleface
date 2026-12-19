import SwiftUI

/// A sheet to type or choose something, with Cancel and Save. It closes after saving. After a failure it stays open, so
/// nothing that was typed is lost.
struct EditSheet<Fields: View>: View {
    let title: LocalizedStringKey
    /// Whether something would be lost by closing the sheet. Then a swipe does not close it.
    let hasChanges: Bool
    let canSave: Bool
    let save: () async throws -> Void
    @ViewBuilder let fields: Fields

    @State private var isSaving = false
    @State private var hasFailed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form { fields }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        // Between the two buttons, a long title gets smaller instead of losing its last word.
                        Text(title)
                            .font(.headline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .accessibilityAddTraits(.isHeader)
                    }
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                            .disabled(isSaving)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save", action: saveAndClose)
                            .disabled(!canSave || isSaving)
                    }
                }
        }
        .interactiveDismissDisabled(hasChanges || isSaving)
        .saveFailureAlert(isPresented: $hasFailed)
    }

    private func saveAndClose() {
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await save()
                dismiss()
            } catch {
                hasFailed = true
            }
        }
    }
}

extension View {
    /// Says that a change was not saved.
    func saveFailureAlert(isPresented: Binding<Bool>) -> some View {
        alert("Could not save your changes", isPresented: isPresented) {
            Button("OK") {}
        } message: {
            Text("Check that this phone has free space, then try again.")
        }
    }

    /// Asks before something is deleted.
    func deleteConfirmation(
        _ title: LocalizedStringKey, isPresented: Binding<Bool>, message: LocalizedStringKey,
        delete: @escaping () -> Void
    ) -> some View {
        alert(title, isPresented: isPresented) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive, action: delete)
        } message: {
            Text(message)
        }
    }

    /// For a field with a name of a person, a family or a group.
    func nameInput() -> some View {
        textInputAutocapitalization(.words).autocorrectionDisabled()
    }
}

/// The notes of a group, a family or a person, in a form.
struct NotesSection: View {
    @Binding var notes: String

    var body: some View {
        Section("Notes") {
            TextField("Notes", text: $notes, axis: .vertical)
                .lineLimit(3...)
        }
    }
}

/// Edits the name and the notes of a group or a family.
struct NameNotesForm: View {
    let title: LocalizedStringKey
    let nameHint: LocalizedStringKey
    let oldName: String
    let oldNotes: String
    let isNameRequired: Bool
    let save: (_ name: String, _ notes: String) async throws -> Void

    @State private var name: String
    @State private var notes: String
    @FocusState private var isNameFocused: Bool

    init(
        title: LocalizedStringKey, nameHint: LocalizedStringKey, oldName: String = "", oldNotes: String = "",
        isNameRequired: Bool = true, save: @escaping (_ name: String, _ notes: String) async throws -> Void
    ) {
        self.title = title
        self.nameHint = nameHint
        self.oldName = oldName
        self.oldNotes = oldNotes
        self.isNameRequired = isNameRequired
        self.save = save
        _name = State(initialValue: oldName)
        _notes = State(initialValue: oldNotes)
    }

    var body: some View {
        EditSheet(
            title: title, hasChanges: name != oldName || notes != oldNotes,
            canSave: !isNameRequired || !name.isBlank, save: { try await save(name, notes) }
        ) {
            Section {
                TextField(nameHint, text: $name)
                    .nameInput()
                    .focused($isNameFocused)
            }
            NotesSection(notes: $notes)
        }
        .onAppear { isNameFocused = isNameRequired && oldName.isEmpty }
    }
}
