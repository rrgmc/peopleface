import CoreGraphics
import Foundation
import Observation

/// Where a crop session gets one of its pictures.
public enum PictureSource: Sendable {
    /// One of the recent photos, or a temporary file, which the session deletes.
    case file(URL)
    /// Makes a temporary file when it is the turn of this picture, as when it has to be downloaded first. The session
    /// deletes the file.
    case loading(@Sendable () async throws -> URL)
}

/// Cuts faces out of one or more pictures, one picture at a time. Only the cropped faces are saved.
///
/// Every picture is first turned into one of the `RecentPhotos`, in the background and in order, so pictures that
/// were not reached can still be opened again later. The temporary files they came from are deleted.
@MainActor @Observable
public final class CropSession {
    public enum Use: Hashable, Sendable {
        /// Every face is for this person.
        case person(Int64)
        /// Each face is for the `target` that the user picks.
        case people
        /// The square becomes the icon of a group. No faces are detected.
        case groupIcon
    }

    /// What was cut out, to be stored.
    public enum Cut: Hashable, Sendable {
        case face(FacePictures, personId: Int64)
        case groupIcon(Data)
    }

    public enum State: Sendable {
        case loading
        case ready(SourcePicture)
        /// The picture could not be opened.
        case failed(any Error)
    }

    public let use: Use
    @ObservationIgnored private let sources: [PictureSource]
    @ObservationIgnored private let detector: any FaceDetector
    @ObservationIgnored private let recentPhotos: RecentPhotos
    @ObservationIgnored private let store: @Sendable (Cut) async throws -> Void

    /// For each picture, the task that makes its recent photo. Empty until `start`.
    @ObservationIgnored private var prepared: [Task<URL, any Error>] = []
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var isClosed = false

    public private(set) var state = State.loading
    public private(set) var photoIndex = 0
    /// From left to right.
    public private(set) var faces: [Box] = []
    public private(set) var selectedFace: Int?
    /// The faces of this picture that were saved for someone.
    public private(set) var doneFaces: Set<Int> = []
    /// The square to cut out, in pixels of the picture.
    public private(set) var crop: Box?
    public private(set) var isSaving = false
    /// Who the next saved face belongs to.
    public var target: Int64?
    /// Everyone who got a face, from any of the pictures.
    public private(set) var savedFor: Set<Int64> = []

    /// Nothing happens before `start`.
    public init(
        sources: [PictureSource], use: Use, detector: any FaceDetector = VisionFaceDetector(),
        recentPhotos: RecentPhotos = RecentPhotos(), store: @escaping @Sendable (Cut) async throws -> Void
    ) {
        self.sources = sources
        self.use = use
        self.detector = detector
        self.recentPhotos = recentPhotos
        self.store = store
        target = initialTarget
    }

    private var initialTarget: Int64? {
        if case .person(let id) = use { id } else { nil }
    }

    // MARK: Pictures

    public var photoCount: Int { sources.count }
    public var remainingPhotos: Int { max(0, photoCount - 1 - photoIndex) }
    public var hasNextPhoto: Bool { remainingPhotos > 0 }

    public var picture: SourcePicture? {
        if case .ready(let picture) = state { picture } else { nil }
    }

    /// Starts with the first picture. Another call does nothing, so a view can call this each time it appears.
    public func start() {
        if isClosed || !prepared.isEmpty || sources.isEmpty { return }
        for source in sources {
            // One after another, so that only one of them is in memory.
            prepared.append(Task { [recentPhotos, previous = prepared.last] in
                _ = await previous?.result
                try Task.checkCancellation()
                return try await Self.recentPhoto(of: source, in: recentPhotos)
            })
        }
        load(0)
    }

    /// Stops all work and deletes the temporary files. Call this when the screen was closed. A face that is being
    /// saved is still saved.
    public func close() {
        isClosed = true
        loadTask?.cancel()
        for task in prepared { task.cancel() }
        for case .file(let url) in sources where !recentPhotos.contains(url) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    public func nextPhoto() {
        if hasNextPhoto && !isSaving { load(photoIndex + 1) }
    }

    private nonisolated static func recentPhoto(
        of source: PictureSource, in recentPhotos: RecentPhotos
    ) async throws -> URL {
        let file = switch source {
        case .file(let url): url
        case .loading(let load): try await load()
        }
        if recentPhotos.contains(file) {
            recentPhotos.touch(file)
            return file
        }
        defer { try? FileManager.default.removeItem(at: file) }
        return try await recentPhotos.add(SourcePicture.decode(file))
    }

    private func load(_ index: Int) {
        loadTask?.cancel()
        if isClosed || !prepared.indices.contains(index) { return }
        photoIndex = index
        state = .loading
        faces = []
        selectedFace = nil
        doneFaces = []
        crop = nil
        target = initialTarget
        loadTask = Task { [prepared = prepared[index]] in
            do {
                let picture = try await SourcePicture.decode(prepared.value)
                try Task.checkCancellation()
                let faces = await detectFaces(in: picture)
                try Task.checkCancellation()
                state = .ready(picture)
                self.faces = faces
                if faces.isEmpty {
                    crop = CropMath.defaultCrop(imageWidth: picture.width, imageHeight: picture.height)
                } else {
                    selectFace(0)
                }
            } catch {
                // After a cancellation, another picture may already be loading.
                if !Task.isCancelled { state = .failed(error) }
            }
        }
    }

    /// Without faces the user can still place the square, so a failed detection is no error.
    private func detectFaces(in picture: SourcePicture) async -> [Box] {
        use == .groupIcon ? [] : (try? await detector.faces(in: picture)) ?? []
    }

    // MARK: Faces and the square

    public func selectFace(_ index: Int) {
        guard let picture, faces.indices.contains(index) else { return }
        selectedFace = index
        crop = CropMath.faceToCrop(faces[index], imageWidth: picture.width, imageHeight: picture.height)
    }

    public func nextFace() {
        if !faces.isEmpty { selectFace(((selectedFace ?? -1) + 1) % faces.count) }
    }

    public func previousFace() {
        if !faces.isEmpty { selectFace(((selectedFace ?? faces.count) + faces.count - 1) % faces.count) }
    }

    /// Selects the face at a pixel of the picture: the smallest one, if boxes overlap.
    public func selectFace(atX x: Double, y: Double) {
        let hit = faces.indices.filter { faces[$0].contains(x: x, y: y) }
        if let index = hit.min(by: { faces[$0].width < faces[$1].width }) { selectFace(index) }
    }

    /// Moves the square by this many pixels of the picture.
    public func moveCrop(dx: Double, dy: Double) {
        guard let picture, let crop else { return }
        self.crop = CropMath.move(crop, dx: dx, dy: dy, imageWidth: picture.width, imageHeight: picture.height)
    }

    /// Resizes the square around its centre, so that a corner is at this pixel of the picture.
    public func resizeCrop(toX x: Double, y: Double) {
        guard let picture, let crop else { return }
        self.crop = CropMath.resize(crop, toX: x, y: y, imageWidth: picture.width, imageHeight: picture.height)
    }

    /// Resizes the square around its centre.
    public func scaleCrop(by factor: Double) {
        guard let picture, let crop else { return }
        self.crop = CropMath.fitSquare(
            centerX: crop.centerX, centerY: crop.centerY, size: crop.width * factor,
            imageWidth: picture.width, imageHeight: picture.height)
    }

    // MARK: Saving

    public var canSave: Bool {
        picture != nil && crop != nil && (use == .groupIcon || target != nil) && !isSaving
    }

    /// Whether leaving now would lose something: faces nobody got yet, or pictures not reached. For one person or
    /// an icon the open picture always counts, because their screen closes after the last one is saved.
    public var isUnfinished: Bool { isPhotoUnfinished || hasNextPhoto }

    private var isPhotoUnfinished: Bool {
        picture != nil && (use != .people || faces.isEmpty || doneFaces.count < faces.count)
    }

    /// Cuts out the square and stores it. Returns false if there is nothing to save. The picture and the square stay:
    /// call `advance` or `nextPhoto` next, or close the screen.
    public func save() async throws -> Bool {
        guard canSave, let picture, let crop else { return false }
        let target = target, face = selectedFace
        isSaving = true
        defer { isSaving = false }
        if use == .groupIcon {
            try await store(.groupIcon(picture.groupIcon(crop)))
        } else if let target {
            try await store(.face(picture.facePictures(crop), personId: target))
            savedFor.insert(target)
            if let face { doneFaces.insert(face) }
        }
        return true
    }

    /// After saving a face for one of several people: goes to the face nobody got yet that is closest to the square,
    /// so the view stays where the user works. If there is none, nothing is selected.
    public func advance() {
        target = initialTarget
        let left = faces.indices.filter { !doneFaces.contains($0) }
        let next = left.min { distance(to: $0) < distance(to: $1) }
        if let next {
            selectFace(next)
        } else if !faces.isEmpty {
            selectedFace = nil
            crop = nil
        }
    }

    private func distance(to face: Int) -> Double {
        guard let crop else { return Double(face) }
        return hypot(faces[face].centerX - crop.centerX, faces[face].centerY - crop.centerY)
    }
}
