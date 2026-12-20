import PeopleFaceCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Lets the user choose pictures from one source, and gives them to the crop screen.
struct PhotoPicker: View {
    let source: PhotoSource
    let use: CropUse
    let navigation: Navigation

    var body: some View {
        switch source {
        case .library: LibraryPicker(maxCount: use.maxCount, finish: finish).ignoresSafeArea()
        case .files: FilePicker(maxCount: use.maxCount, finish: finish).ignoresSafeArea()
        case .camera: CameraPicker(finish: finish).ignoresSafeArea()
        case .recent: RecentPhotosView { finish([.file($0)]) }
        }
    }

    private func finish(_ pictures: [PictureSource]) {
        if pictures.isEmpty {
            navigation.sheet = nil
        } else {
            navigation.open(.crop(CropRequest(pictures: pictures, use: use)))
        }
    }
}

/// The photo library. The system shows it, so the app needs no permission and sees only the chosen photos.
private struct LibraryPicker: UIViewControllerRepresentable {
    let maxCount: Int
    let finish: ([PictureSource]) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = maxCount
        configuration.selection = .ordered
        configuration.preferredAssetRepresentationMode = .current // Converting to JPEG first only takes time.
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: PHPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    final class Coordinator: PHPickerViewControllerDelegate {
        let finish: ([PictureSource]) -> Void

        init(finish: @escaping ([PictureSource]) -> Void) { self.finish = finish }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            finish(results.map { result in
                let photo = LibraryPhoto(provider: result.itemProvider)
                return .loading { try await photo.copy() }
            })
        }
    }
}

/// A chosen photo, which may have to be downloaded from iCloud first.
private struct LibraryPhoto: @unchecked Sendable {
    let provider: NSItemProvider // May be used on any thread, but is not marked so.

    /// Copies the photo to a temporary file. It is never in memory as a whole.
    func copy() async throws -> URL {
        let loading = Loading()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                loading.progress = provider.loadFileRepresentation(for: .image) { file, _, error in
                    continuation.resume(with: Result {
                        guard let file else { throw error ?? CocoaError(.fileReadUnknown) }
                        return try TemporaryPictures.move(file) // The system deletes it after this function.
                    })
                }
            }
        } onCancel: {
            loading.cancel()
        }
    }

    /// Cancels the progress, also when that is asked for before there is one.
    private final class Loading: @unchecked Sendable {
        private let lock = NSLock()
        private var isCancelled = false
        private var current: Progress?

        var progress: Progress? {
            get { lock.withLock { current } }
            set {
                if lock.withLock({ current = newValue; return isCancelled }) { newValue?.cancel() }
            }
        }

        func cancel() {
            lock.withLock { isCancelled = true; return current }?.cancel()
        }
    }
}

/// The files of this phone and of cloud drives.
private struct FilePicker: UIViewControllerRepresentable {
    let maxCount: Int
    let finish: ([PictureSource]) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // The system downloads and copies the files, so they can be read for as long as needed.
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.image], asCopy: true)
        picker.allowsMultipleSelection = maxCount > 1
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(maxCount: maxCount, finish: finish) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let maxCount: Int
        let finish: ([PictureSource]) -> Void

        init(maxCount: Int, finish: @escaping ([PictureSource]) -> Void) {
            self.maxCount = maxCount
            self.finish = finish
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            // The system gives them in no particular order.
            let files = urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            for file in files.dropFirst(maxCount) { try? FileManager.default.removeItem(at: file) }
            finish(files.prefix(maxCount).map { .file((try? TemporaryPictures.move($0)) ?? $0) })
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish([]) }
    }
}

/// The camera of the system, for one photo. The photo is not added to the photo library.
private struct CameraPicker: UIViewControllerRepresentable {
    let finish: ([PictureSource]) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let finish: ([PictureSource]) -> Void

        init(finish: @escaping ([PictureSource]) -> Void) { self.finish = finish }

        func imagePickerController(
            _ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            guard let photo = info[.originalImage] as? UIImage else { return finish([]) }
            finish([.loading { try await Self.write(photo) }])
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finish([]) }

        /// The camera gives the photo only in memory.
        @concurrent private static func write(_ photo: UIImage) async throws -> URL {
            guard let data = photo.jpegData(compressionQuality: 0.95) else { throw PictureError.failed }
            let file = try TemporaryPictures.newFile()
            try data.write(to: file)
            return file
        }
    }
}

/// The last pictures that faces were cut from, newest first.
private struct RecentPhotosView: View {
    let choose: (URL) -> Void
    @State private var photos = RecentPhotos().list()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(spacing: 6), count: 3), spacing: 6) {
                    ForEach(Array(photos.enumerated()), id: \.element) { index, photo in
                        Button { choose(photo) } label: { PictureTile(url: photo) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("Photo \(index + 1) of \(photos.count)"))
                    }
                }
                .padding()
            }
            .navigationTitle("Recent photos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// A small square with the middle of a picture.
struct PictureTile: View {
    let url: URL
    @State private var picture: SourcePicture?

    var body: some View {
        Color(.systemGray5)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let picture {
                    Image(decorative: picture.cgImage, scale: 1)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipShape(.rect(cornerRadius: 6))
            .contentShape(.rect)
            .task { picture = try? await SourcePicture.decode(url, maxSide: 600) }
    }
}
