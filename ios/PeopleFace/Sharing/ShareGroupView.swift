import PeopleFaceCore
import SwiftUI

/// Asks how to send a group to other people, and then opens the share sheet of the system with the file.
struct ShareGroupView: View {
    let database: AppDatabase
    let group: GroupRecord
    let peopleCount: Int

    private enum Format { case group, pdf }

    @State private var format = Format.group
    @State private var includesNotes = false
    @State private var isWriting = false
    @State private var file: ShareFile?
    @State private var wasShared = false
    @State private var hasFailed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("""
                        This sends the faces and names of \(peopleCount) people. You can't take back a copy once it \
                        is sent.
                        """)
                }
                Section {
                    option(.group, "Group for PeopleFace", hint: "People with the app can add the group to it.")
                    option(
                        .pdf, "PDF with faces and names",
                        hint: "Opens on any phone or computer, and can be printed.")
                }
                if format == .group {
                    Section { Toggle("Include my notes", isOn: $includesNotes) }
                }
            }
            .disabled(isWriting)
            .navigationTitle("Share group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isWriting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isWriting {
                        ProgressView()
                    } else {
                        // With a symbol, so the title has room in every language.
                        Button("Share", systemImage: "square.and.arrow.up", action: writeFile)
                    }
                }
            }
        }
        .interactiveDismissDisabled(isWriting)
        .sheet(item: $file) { file in
            ShareSheet(url: file.url) { completed in
                wasShared = completed
                self.file = nil
            }
            .ignoresSafeArea()
            .presentationDetents([.medium, .large])
            .onDisappear {
                file.remove()
                if wasShared { dismiss() }
            }
        }
        .alert("Could not share this group.", isPresented: $hasFailed) {
            Button("OK") {}
        }
    }

    private func option(_ option: Format, _ title: LocalizedStringKey, hint: LocalizedStringKey) -> some View {
        Button { format = option } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(hint)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if format == option {
                    Image(systemName: "checkmark")
                        .bold()
                        .foregroundStyle(.tint)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(format == option ? .isSelected : [])
    }

    private func writeFile() {
        isWriting = true
        wasShared = false
        Task {
            defer { isWriting = false }
            do {
                file = try await makeFile()
            } catch {
                hasFailed = true
            }
        }
    }

    private func makeFile() async throws -> ShareFile {
        switch format {
        case .group:
            try await ShareFile.make(named: GroupFile.fileName(for: group.name)) { url in
                try await database.writeGroup(group.id, includeNotes: includesNotes, to: url)
            }
        case .pdf:
            try await ShareFile.make(named: GroupFile.fileName(for: group.name, extension: "pdf")) { url in
                try await database.writeFaceSheet(
                    groupId: group.id, individualsTitle: String(localized: "Individuals"), to: url)
            }
        }
    }
}
