import AVFoundation
import PeopleFaceCore
import PictureInbox
import SwiftUI

/// Where pictures can come from.
enum PhotoSource: Hashable {
    case library, files, camera, recent

    /// How many pictures can be chosen at once.
    static let maxCount = 10
}

/// What faces are cut out for.
enum CropUse: Hashable {
    case person(Int64)
    /// Each face can be for anyone of this family.
    case family(Int64)
    /// Each face can be for anyone of this group.
    case group(Int64)
    /// The square becomes the icon of this group.
    case groupIcon(Int64)

    var maxCount: Int {
        if case .groupIcon = self { 1 } else { PhotoSource.maxCount }
    }
}

/// Pictures for the crop screen. Their temporary files are deleted by that screen.
struct CropRequest: Hashable, Identifiable {
    let id = UUID()
    let pictures: [PictureSource]
    let use: CropUse

    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// The folder for pictures until the crop screen has made recent photos of them.
enum TemporaryPictures {
    private static let folder = URL.temporaryDirectory.appending(path: "pictures", directoryHint: .isDirectory)

    static func newFile() throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: UUID().uuidString, directoryHint: .notDirectory)
    }

    /// Takes over a file that is already a copy for this app.
    static func move(_ file: URL) throws -> URL {
        let target = try newFile()
        try FileManager.default.moveItem(at: file, to: target)
        return target
    }

    /// Takes over pictures from the share extension.
    static func take(_ set: PictureSet) throws -> [URL] {
        guard let inbox = PictureInbox.inAppGroup() else { throw CocoaError(.fileNoSuchFile) }
        return try inbox.take(set, into: folder)
    }

    /// Removes what is left if the app was stopped while faces were cut out.
    static func removeAll() {
        try? FileManager.default.removeItem(at: folder)
    }
}

/// A menu to choose where the pictures come from.
struct PhotoSourceMenu<Label: View>: View {
    let use: CropUse
    @ViewBuilder let label: Label
    @Environment(Navigation.self) private var navigation

    var body: some View {
        Menu {
            Button("From gallery", systemImage: "photo.on.rectangle") { open(.library) }
            Button("From files", systemImage: "folder") { open(.files) }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take photo", systemImage: "camera", action: takePhoto)
            }
            if navigation.hasRecentPhotos {
                Button("Recent photos", systemImage: "clock.arrow.circlepath") { open(.recent) }
            }
        } label: {
            label
        }
    }

    private func open(_ source: PhotoSource) {
        navigation.sheet = .photos(source, use)
    }

    private func takePhoto() {
        Task {
            // Asks only the first time.
            if await AVCaptureDevice.requestAccess(for: .video) {
                open(.camera)
            } else {
                navigation.isShowingCameraProblem = true
            }
        }
    }
}

extension View {
    /// Says how to allow the camera again.
    func cameraProblemAlert(isPresented: Binding<Bool>) -> some View {
        alert("PeopleFace cannot use the camera", isPresented: isPresented) {
            Button("Cancel", role: .cancel) {}
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
        } message: {
            Text("Allow the camera for PeopleFace in the Settings of this phone.")
        }
    }
}
