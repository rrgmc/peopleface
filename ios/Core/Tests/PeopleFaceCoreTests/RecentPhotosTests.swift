import Foundation
import Testing
@testable import PeopleFaceCore

/// The cases of `RecentPhotosTest.kt`, and what differs on iOS.
struct RecentPhotosTests {
    private let folder: TemporaryFolder
    private let recent: RecentPhotos
    private let picture: SourcePicture

    init() throws {
        folder = try TemporaryFolder()
        recent = RecentPhotos(folder: folder.file("app/recent"))
        picture = SourcePicture(cgImage: try drawn(8, 8) { _ in })
    }

    private func setDate(_ url: URL, _ seconds: Double) throws {
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: seconds)], ofItemAtPath: url.path())
    }

    @Test func keepsOnlyTheNewestTen() async throws {
        #expect(recent.list().isEmpty)
        var added: [URL] = []
        for i in 1...12 {
            added.append(try await recent.add(picture))
            try setDate(added.last!, 1000 * Double(i))
        }
        added.append(try await recent.add(picture))
        let newest: [URL] = added.suffix(RecentPhotos.maxCount).reversed()
        #expect(recent.list() == newest)

        try recent.clear()
        #expect(recent.list().isEmpty)
    }

    @Test func touchMovesToTop() async throws {
        let a = try await recent.add(picture)
        try setDate(a, 1000)
        let b = try await recent.add(picture)
        try setDate(b, 2000)
        #expect(recent.list() == [b, a])
        recent.touch(a)
        #expect(recent.list() == [a, b])
    }

    @Test func newFileStaysWhenTheOthersLookNewer() async throws {
        for _ in 1...10 { try setDate(await recent.add(picture), Date.now.timeIntervalSince1970 + 86_400) }
        let added = try await recent.add(picture)
        #expect(recent.list().count == RecentPhotos.maxCount)
        #expect(recent.list().last == added)
    }

    @Test func tellsItsFilesFromNewPictures() async throws {
        let added = try await recent.add(picture)
        #expect(recent.contains(added))
        #expect(recent.contains(added.resolvingSymlinksInPath()))
        #expect(!recent.contains(folder.file(added.lastPathComponent)))
        #expect(!recent.contains(folder.file("app/recent/picked_1")))
    }

    @Test func storedPictureCanBeDecodedAgain() async throws {
        let original = try await SourcePicture.decode(Shared.picture("1"))
        let again = try await SourcePicture.decode(recent.add(original))
        #expect(again.width == 512 && again.height == 512)
        #expect(try again.cgImage.pixel(256, 256).isNear(original.cgImage.pixel(256, 256), within: 12))
    }

    @Test func folderIsLeftOutOfTheBackup() async throws {
        _ = try await recent.add(picture)
        let values = try folder.file("app/recent").resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }
}
