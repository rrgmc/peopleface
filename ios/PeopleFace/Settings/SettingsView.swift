import PeopleFaceCore
import SwiftUI
import UniformTypeIdentifiers

/// Settings: the backup, the recent photos, and the way to About.
struct SettingsView: View {
    let database: AppDatabase
    let navigation: Navigation
    @Environment(\.dismiss) private var dismiss

    private enum Work { case exporting, importing }

    @State private var work: Work?
    @State private var exportFile: ShareFile?
    @State private var wasShared = false
    @State private var isExportDone = false
    @State private var isChoosingFile = false
    @State private var fileToImport: URL?
    @State private var isConfirmingImport = false
    @State private var isImportDone = false
    @State private var problem: Problem?
    @State private var isShowingProblem = false

    var body: some View {
        NavigationStack {
            Form {
                backupSection
                RecentPhotosSection()
                Section {
                    NavigationLink { AboutView() } label: { Label("About", systemImage: "info.circle") }
                }
            }
                .navigationTitle("Settings")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Close") { dismiss() }
                            .disabled(work != nil)
                    }
                }
        }
        .interactiveDismissDisabled(work != nil)
        // A received group must not close the settings in the middle of something.
        .onChange(of: isBusy) { navigation.isSheetBusy = isBusy }
        .sheet(item: $exportFile) { file in
            ShareSheet(url: file.url) { completed in
                wasShared = completed
                exportFile = nil
            }
            .ignoresSafeArea()
            .presentationDetents([.medium, .large])
            .onDisappear {
                file.remove()
                if wasShared { finishExport() }
            }
        }
        // A type made by another app could be a database without being plain data.
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.data, .database]) { result in
            switch result {
            case .success(let url):
                fileToImport = url
                isConfirmingImport = true
            case .failure:
                show(.importing(.unreadable))
            }
        }
        .alert("Import database", isPresented: $isConfirmingImport, presenting: fileToImport) { url in
            Button("Cancel", role: .cancel) {}
            Button("Replace", role: .destructive) { importDatabase(from: url) }
        } message: { _ in
            Text("All current data will be replaced by the contents of the selected file. This cannot be undone.")
        }
        .alert("Database restored", isPresented: $isImportDone) {
            Button("OK") { dismiss() }
        } message: {
            Text("The app now shows the restored data.")
        }
        .alert(problem.map { Text($0.title) } ?? Text(verbatim: ""), isPresented: $isShowingProblem, presenting: problem) { _ in
            Button("OK") {}
        } message: { problem in
            Text(problem.message)
        }
    }

    private var isBusy: Bool {
        work != nil || exportFile != nil || isChoosingFile || isConfirmingImport || isImportDone || isShowingProblem
    }

    private var backupSection: some View {
        Section {
            Button(action: exportDatabase) {
                label("Export database", systemImage: "square.and.arrow.up", isWorking: work == .exporting)
            }
            Button { isChoosingFile = true } label: {
                label("Import database", systemImage: "square.and.arrow.down", isWorking: work == .importing)
            }
        } header: {
            Text("Backup")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text("""
                    Everything, including photos, is stored in a single database file. Export it to keep a copy \
                    (Files, computer…) and import it to restore on this or another phone.
                    """)
                if let size = database.fileSize {
                    Text("Database size: \(size.formatted(.byteCount(style: .file)))")
                }
                if isExportDone {
                    Label("Database exported.", systemImage: "checkmark.circle")
                }
            }
        }
        .disabled(work != nil)
    }

    private func label(_ title: LocalizedStringKey, systemImage: String, isWorking: Bool) -> some View {
        HStack {
            // A disabled button in a form turns black instead of gray.
            Label(title, systemImage: systemImage)
                .foregroundStyle(work == nil ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            if isWorking {
                Spacer()
                ProgressView()
            }
        }
    }

    private func exportDatabase() {
        work = .exporting
        isExportDone = false
        wasShared = false
        Task {
            defer { work = nil }
            do {
                exportFile = try await ShareFile.make(named: backupName) { try await database.exportBackup(to: $0) }
            } catch {
                show(.exporting)
            }
        }
    }

    /// The same name as on Android: `peopleface-yyyyMMdd-HHmm.db`.
    private var backupName: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmm"
        return "peopleface-\(formatter.string(from: .now)).db"
    }

    private func finishExport() {
        isExportDone = true
        AccessibilityNotification.Announcement(String(localized: "Database exported.")).post()
    }

    private func importDatabase(from url: URL) {
        work = .importing
        isExportDone = false
        Task {
            defer { work = nil }
            do throws(DatabaseFileError) {
                try await database.importBackup(from: url)
                isImportDone = true
            } catch {
                show(.importing(.init(error)))
            }
        }
    }

    private func show(_ problem: Problem) {
        self.problem = problem
        isShowingProblem = true
    }
}

/// Why an export or import did not work, in words for the user.
private enum Problem {
    enum ImportProblem {
        case notPeopleFace, newerVersion, damaged, unreadable

        init(_ error: DatabaseFileError) {
            self = switch error {
            case .notPeopleFace: .notPeopleFace
            case .newerVersion: .newerVersion
            case .damaged: .damaged
            case .failed: .unreadable
            }
        }
    }

    case exporting
    case importing(ImportProblem)

    var title: LocalizedStringKey {
        switch self {
        case .exporting: "Export failed"
        case .importing: "Import failed"
        }
    }

    var message: LocalizedStringKey {
        switch self {
        case .exporting:
            "Check that this phone has free space, then try again."
        case .importing(.notPeopleFace):
            "This file is not a PeopleFace database. Your data was not changed."
        case .importing(.newerVersion):
            "This database is from a newer version of PeopleFace. Update the app to import it. Your data was not changed."
        case .importing(.damaged):
            "This database is damaged. Your data was not changed."
        case .importing(.unreadable):
            "The file could not be imported. Check that it can be opened and that this phone has free space. Your data was not changed."
        }
    }
}
