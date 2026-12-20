import Foundation
import os
import Testing
@testable import PeopleFaceCore

@MainActor
struct CropSessionTests {
    private let folder: TemporaryFolder
    private let recent: RecentPhotos
    private let stored = Stored()
    /// Three faces in a row, the first two close together. The middle one has a smaller one inside.
    private static let faces = [
        Box(left: 0.1, top: 0.4, right: 0.2, bottom: 0.6), Box(left: 0.3, top: 0.4, right: 0.4, bottom: 0.6),
        Box(left: 0.8, top: 0.4, right: 0.9, bottom: 0.6),
    ]

    init() throws {
        folder = try TemporaryFolder()
        recent = RecentPhotos(folder: folder.file("recent"))
    }

    /// Keeps what a session stores.
    private final class Stored: Sendable {
        private let values = OSAllocatedUnfairLock(initialState: [CropSession.Cut]())
        var cuts: [CropSession.Cut] { values.withLock { $0 } }
        func add(_ cut: CropSession.Cut) { values.withLock { $0.append(cut) } }
    }

    private struct Failure: Error {}

    private struct FailingDetector: FaceDetector {
        func faces(in picture: SourcePicture) async throws -> [Box] { throw Failure() }
    }

    /// Does not answer until its task is cancelled, and then finds a face anyway.
    private struct StuckDetector: FaceDetector {
        let started: AsyncStream<Void>.Continuation

        func faces(in picture: SourcePicture) async throws -> [Box] {
            started.yield()
            try? await Task.sleep(for: .seconds(60))
            return [Box(left: 0, top: 0, right: 10, bottom: 10)]
        }
    }

    /// A temporary file with a picture of this width, so the pictures can be told apart.
    private func source(width: Int = 1000) throws -> URL {
        let url = folder.file("picked_\(width)_\(UUID().uuidString).jpg")
        try encoded(drawn(width, 500) { $0.fill(CGRect(x: 0, y: 0, width: width, height: 500), 0.2, 0.5, 0.8) })
            .write(to: url)
        return url
    }

    private func session(
        _ sources: [URL], _ use: CropSession.Use = .people,
        detector: any FaceDetector = FixedFaceDetector(faces)
    ) -> CropSession {
        session(sources.map { .file($0) }, use, detector: detector)
    }

    private func session(
        _ sources: [PictureSource], _ use: CropSession.Use = .people,
        detector: any FaceDetector = FixedFaceDetector(faces)
    ) -> CropSession {
        CropSession(sources: sources, use: use, detector: detector, recentPhotos: recent) { [stored] in stored.add($0) }
    }

    private func loaded(_ session: CropSession) async throws {
        session.start()
        try await finishLoading(session)
    }

    private func finishLoading(_ session: CropSession) async throws {
        for _ in 0..<2000 {
            guard case .loading = session.state else { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("The picture did not load")
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path()) }

    // MARK: Pictures

    @Test func opensAPictureWithItsFirstFace() async throws {
        let file = try source()
        let session = session([file])
        #expect(!session.canSave)
        try await loaded(session)

        #expect(session.picture?.width == 1000)
        #expect(session.faces.map(\.centerX) == [150, 350, 850])
        #expect(session.selectedFace == 0)
        #expect(session.crop == CropMath.faceToCrop(session.faces[0], imageWidth: 1000, imageHeight: 500))
        #expect(session.photoCount == 1 && session.photoIndex == 0 && !session.hasNextPhoto)
        #expect(!exists(file))
        #expect(recent.list().count == 1)
    }

    @Test func goesThroughPicturesInOrder() async throws {
        let files = try [source(width: 900), source(width: 800), source(width: 700)]
        let session = session(files)
        try await loaded(session)
        session.target = 7
        #expect(try await session.save())
        #expect(session.remainingPhotos == 2)

        session.nextPhoto()
        #expect(session.picture == nil && session.crop == nil && session.target == nil)
        #expect(session.doneFaces.isEmpty)
        try await finishLoading(session)
        #expect(session.photoIndex == 1 && session.picture?.width == 800)
        #expect(session.savedFor == [7])

        session.nextPhoto()
        try await finishLoading(session)
        #expect(session.picture?.width == 700 && !session.hasNextPhoto)
        session.nextPhoto()
        #expect(session.photoIndex == 2 && session.picture != nil)
        #expect(files.allSatisfy { !exists($0) })
        #expect(recent.list().count == 3)
    }

    @Test func skippingAPictureIgnoresItsFaces() async throws {
        let (started, continuation) = AsyncStream.makeStream(of: Void.self)
        let session = try session([source(width: 900), source(width: 800)], detector: StuckDetector(started: continuation))
        session.start()
        var starts = started.makeAsyncIterator()
        await starts.next()
        session.nextPhoto()
        await starts.next()
        // The first detection has ended by now or ends soon, and must not change the second picture.
        try await Task.sleep(for: .milliseconds(50))
        #expect(session.photoIndex == 1 && session.faces.isEmpty)
        guard case .loading = session.state else {
            Issue.record("The result of the skipped picture was used")
            return
        }
        session.close()
    }

    @Test func recentPhotoIsUsedAgainAndKept() async throws {
        let old = try await recent.add(SourcePicture.decode(Shared.picture("1")))
        let newer = try await recent.add(SourcePicture.decode(Shared.picture("2")))
        try FileManager.default.setAttributes([.modificationDate: Date.distantPast], ofItemAtPath: old.path())
        let session = session([old])
        try await loaded(session)
        session.close()
        #expect(recent.list().map(\.lastPathComponent) == [old, newer].map(\.lastPathComponent))
    }

    @Test func brokenPictureDoesNotStopTheNext() async throws {
        let broken = folder.file("broken.jpg")
        try Data("no picture".utf8).write(to: broken)
        let session = try session([broken, source()])
        try await loaded(session)
        guard case .failed(PictureError.unreadable) = session.state else {
            Issue.record("Wrong state: \(session.state)")
            return
        }
        #expect(!session.canSave && session.isUnfinished)
        #expect(!exists(broken))

        session.nextPhoto()
        try await finishLoading(session)
        #expect(session.picture != nil)
    }

    @Test func picturesAreLoadedWhenItIsTheirTurn() async throws {
        let first = try source(width: 900), third = try source(width: 700)
        let session = session([.loading { first }, .loading { throw Failure() }, .loading { third }])
        #expect(exists(first))
        try await loaded(session)
        #expect(session.picture?.width == 900)
        session.nextPhoto()
        try await finishLoading(session)
        guard case .failed(is Failure) = session.state else {
            Issue.record("Wrong state: \(session.state)")
            return
        }
        session.nextPhoto()
        try await finishLoading(session)
        #expect(session.picture?.width == 700)
        #expect(!exists(first) && !exists(third))
    }

    @Test func closingWhileAPictureIsLoadedDeletesIt() async throws {
        let file = try source()
        let (started, continuation) = AsyncStream.makeStream(of: Void.self)
        let session = session([.loading {
            continuation.yield()
            try? await Task.sleep(for: .seconds(60)) // Like a system function that cannot be stopped.
            return file
        }])
        session.start()
        var starts = started.makeAsyncIterator()
        await starts.next()
        session.close()
        for _ in 0..<2000 where exists(file) { try await Task.sleep(for: .milliseconds(5)) }
        #expect(!exists(file))
        #expect(recent.list().isEmpty && session.picture == nil)
    }

    @Test func closingDeletesTheTemporaryFiles() async throws {
        let (started, continuation) = AsyncStream.makeStream(of: Void.self)
        let files = try [source(width: 900), source(width: 800), source(width: 700)]
        let session = session(files, detector: StuckDetector(started: continuation))
        session.start()
        var starts = started.makeAsyncIterator()
        await starts.next()
        session.close()
        session.start()
        session.nextPhoto()
        #expect(session.photoIndex == 0)
        #expect(files.allSatisfy { !exists($0) })
        try await Task.sleep(for: .milliseconds(50))
        #expect(session.picture == nil)
    }

    @Test func nothingHappensBeforeTheStart() throws {
        let file = try source()
        _ = session([file])
        #expect(exists(file))
        let closed = session([file])
        closed.close()
        #expect(!exists(file))
    }

    // MARK: Faces and the square

    @Test func startsWithTheSquareInTheMiddleWithoutFaces() async throws {
        for detector in [FailingDetector(), FixedFaceDetector([])] as [any FaceDetector] {
            let session = try session([source()], detector: detector)
            try await loaded(session)
            #expect(session.faces.isEmpty && session.selectedFace == nil)
            #expect(session.crop == CropMath.defaultCrop(imageWidth: 1000, imageHeight: 500))
            session.nextFace()
            session.previousFace()
            #expect(session.selectedFace == nil)
        }
    }

    @Test func stepsThroughTheFacesAndAround() async throws {
        let session = try session([source()])
        try await loaded(session)
        session.previousFace()
        #expect(session.selectedFace == 2)
        session.nextFace()
        #expect(session.selectedFace == 0)
        session.nextFace()
        #expect(session.selectedFace == 1)
        session.previousFace()
        #expect(session.selectedFace == 0)
    }

    @Test func tapSelectsTheSmallestFace() async throws {
        let inner = Box(left: 0.32, top: 0.45, right: 0.36, bottom: 0.55)
        let session = try session([source()], detector: FixedFaceDetector(Self.faces + [inner]))
        try await loaded(session)
        session.selectFace(atX: 340, y: 250)
        #expect(session.selectedFace.map { session.faces[$0].width.rounded() } == 40)
        let crop = session.crop
        session.selectFace(atX: 600, y: 20)
        #expect(session.crop == crop)
    }

    @Test func squareStaysInThePicture() async throws {
        let session = try session([source()], detector: FixedFaceDetector([]))
        try await loaded(session)
        #expect(session.crop == Box(left: 350, top: 100, right: 650, bottom: 400))
        session.moveCrop(dx: -50, dy: 20)
        #expect(session.crop == Box(left: 300, top: 120, right: 600, bottom: 420))
        session.resizeCrop(toX: 350, y: 250)
        #expect(session.crop == Box(left: 350, top: 170, right: 550, bottom: 370))
        session.scaleCrop(by: 0.5)
        #expect(session.crop == Box(left: 400, top: 220, right: 500, bottom: 320))
        session.moveCrop(dx: 9000, dy: 9000)
        #expect(session.crop == Box(left: 900, top: 400, right: 1000, bottom: 500))
    }

    // MARK: Saving

    @Test func savesFacesForSeveralPeople() async throws {
        let session = try session([source()])
        try await loaded(session)
        #expect(!session.canSave)
        #expect(try await session.save() == false)

        session.selectFace(2)
        session.target = 5
        #expect(session.canSave)
        #expect(try await session.save())
        #expect(session.doneFaces == [2] && session.savedFor == [5] && !session.isSaving)
        guard case .face(let pictures, personId: 5) = stored.cuts.first else {
            Issue.record("Not stored: \(stored.cuts)")
            return
        }
        // The face is 100 pixels high; its square is 1.9 times that, and is not made larger.
        #expect(try StoredPicture(pictures.image).size == [190, 190])

        // The closest one is next, not the first.
        session.advance()
        #expect(session.selectedFace == 1 && session.target == nil)
        for _ in 0..<2 {
            #expect(session.isUnfinished)
            session.target = 6
            #expect(try await session.save())
            session.advance()
        }
        #expect(session.doneFaces == [0, 1, 2] && session.savedFor == [5, 6])
        #expect(session.selectedFace == nil && session.crop == nil)
        #expect(!session.canSave && !session.isUnfinished)
        session.previousFace()
        #expect(session.selectedFace == 2)
    }

    @Test func onePersonGetsAFaceFromEveryPicture() async throws {
        let session = try session([source(), source()], .person(3))
        try await loaded(session)
        #expect(try await session.save())
        session.nextPhoto()
        try await finishLoading(session)
        #expect(session.target == 3)
        #expect(try await session.save())
        #expect(stored.cuts.count == 2 && session.savedFor == [3])
    }

    @Test func iconIsCutWithoutFaces() async throws {
        let session = try session([source()], .groupIcon)
        try await loaded(session)
        #expect(session.faces.isEmpty)
        #expect(session.canSave && session.isUnfinished)
        #expect(try await session.save())
        guard case .groupIcon(let icon) = stored.cuts.first else {
            Issue.record("Not stored: \(stored.cuts)")
            return
        }
        #expect(try StoredPicture(icon).size == [192, 192])
        #expect(session.savedFor.isEmpty)
    }

    @Test func failedSaveChangesNothing() async throws {
        let session = CropSession(
            sources: [.file(try source())], use: .people, detector: FixedFaceDetector(Self.faces), recentPhotos: recent
        ) { _ in throw Failure() }
        try await loaded(session)
        session.target = 5
        await #expect(throws: Failure.self) { try await session.save() }
        #expect(session.doneFaces.isEmpty && session.savedFor.isEmpty && session.canSave)
    }
}
