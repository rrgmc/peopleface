import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import PictureInbox

/// The pictures are generated. Each one has another width, to tell them apart.
final class PictureInboxTests {
    private let files = FileManager.default
    private let root: URL
    private let inbox: PictureInbox

    init() throws {
        root = files.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        inbox = PictureInbox(container: root.appending(path: "container"))
    }

    deinit { try? files.removeItem(at: root) }

    // MARK: Helpers

    private func picture(_ width: Int, as type: UTType = .png, name: String? = nil) throws -> URL {
        let context = try #require(CGContext(
            data: nil, width: width, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let url = root.appending(path: name ?? "\(width)")
        let target = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(target, try #require(context.makeImage()), nil)
        try #require(CGImageDestinationFinalize(target))
        return url
    }

    private func file(_ name: String, _ content: Data) throws -> URL {
        let url = root.appending(path: name)
        try content.write(to: url)
        return url
    }

    /// What iOS gives for a `UIImage`: an archive with these values in it.
    private func imageObject(_ picture: Data?, orientation: Int = 0, name: String = "object") throws -> URL {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        archiver.setClassName("UIImage", for: FakeImage.self)
        archiver.encode(FakeImage(picture, orientation), forKey: NSKeyedArchiveRootObjectKey)
        return try file(name, archiver.encodedData)
    }

    private func properties(_ url: URL) throws -> [CFString: Any] {
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }

    private func widths(_ urls: [URL]) throws -> [Int] {
        try urls.map { try #require(try properties($0)[kCGImagePropertyPixelWidth] as? Int) }
    }

    /// Everything in the container that is not a folder.
    private func allFiles() -> [String] {
        let all = files.enumerator(at: root.appending(path: "container"), includingPropertiesForKeys: nil)
        return (all?.allObjects as? [URL] ?? []).filter { !$0.hasDirectoryPath }.map(\.lastPathComponent)
    }

    private func addSet(_ width: Int, at date: Date = .now) throws {
        let new = try inbox.newSet(at: date)
        try new.add(try picture(width), at: 0)
        #expect(try new.finish())
    }

    // MARK: Writing

    @Test func emptyInbox() {
        #expect(inbox.sets().isEmpty)
        inbox.cleanUp()
    }

    @Test func showsASetOnlyWhenItIsComplete() throws {
        let source = try picture(1)
        let new = try inbox.newSet()
        try new.add(source, at: 0)
        #expect(inbox.sets().isEmpty)
        #expect(try new.finish())

        let sets = inbox.sets()
        #expect(sets.count == 1)
        #expect(try Data(contentsOf: sets[0].pictures[0]) == Data(contentsOf: source))
        // Now it is too late to discard it.
        new.discard()
        #expect(inbox.sets() == sets)
    }

    @Test func keepsTheOrderOfThePictures() throws {
        let new = try inbox.newSet()
        for position in (0..<10).reversed() { try new.add(try picture(position + 1), at: position) }
        #expect(throws: NewPictureSet.Problem.full) { try new.add(try self.picture(11), at: 10) }
        _ = try new.finish()
        #expect(try widths(inbox.sets()[0].pictures) == Array(1...10))
    }

    @Test func namesFilesByWhatIsInThem() throws {
        let new = try inbox.newSet()
        try new.add(try picture(1, as: .jpeg, name: "Ana & Bia.png"), at: 0)
        try new.add(try picture(2, as: .heic, name: "b.sh"), at: 1)
        try new.add(try picture(3, as: .png, name: "c"), at: 2)
        _ = try new.finish()
        #expect(inbox.sets()[0].pictures.map(\.lastPathComponent) == ["01.jpeg", "02.heic", "03.png"])
    }

    @Test func onePictureThatFailsDoesNotLoseTheOthers() throws {
        let folder = root.appending(path: "folder.jpg", directoryHint: .isDirectory)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let new = try inbox.newSet()
        try new.add(try picture(1), at: 0)
        for wrong in [
            folder, root.appending(path: "missing.jpg"), try file("empty.jpg", Data()),
            try file("text.jpg", Data("not a picture".utf8)), try imageObject(nil, name: "object without picture"),
            try imageObject(Data("not a picture".utf8), name: "object with something else"),
        ] {
            #expect(throws: (any Error).self, "\(wrong.lastPathComponent)") { try new.add(wrong, at: 1) }
        }
        try new.add(try picture(6), at: 5)
        #expect(allFiles().sorted() == ["01.png", "06.png"])
        #expect(try new.finish())
        #expect(try widths(inbox.sets()[0].pictures) == [1, 6])
    }

    @Test func copiesTheFileBehindALink() throws {
        let link = root.appending(path: "link.jpg")
        let source = try picture(1)
        try files.createSymbolicLink(at: link, withDestinationURL: source)
        let new = try inbox.newSet()
        try new.add(link, at: 0)
        _ = try new.finish()
        try files.removeItem(at: source)
        #expect(try widths(inbox.sets()[0].pictures) == [1])
    }

    /// The numbers of `UIImage.Orientation`, and what each is in a file.
    @Test(arguments: [(0, 1), (1, 3), (2, 8), (3, 6), (4, 2), (5, 4), (6, 5), (7, 7), (99, 1)])
    func takesThePictureOutOfAnImageObject(number: Int, inFile: Int) throws {
        let new = try inbox.newSet()
        let png = try Data(contentsOf: picture(7))
        try new.add(try imageObject(png, orientation: number, name: "image.jpeg"), at: 0)
        #expect(allFiles() == ["01.png"])
        _ = try new.finish()

        let taken = inbox.sets()[0].pictures[0]
        let orientation = try properties(taken)[kCGImagePropertyOrientation] as? Int
        #expect((orientation ?? 1) == inFile)
        // Read in the way that the app does, it is upright.
        let source = try #require(CGImageSourceCreateWithURL(taken as CFURL, nil))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 100,
        ]
        let upright = try #require(CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary))
        #expect(upright.width == (inFile < 5 ? 7 : 100))
        #expect(upright.height == (inFile < 5 ? 100 : 7))
    }

    @Test func aSetWithoutPicturesIsNotShown() throws {
        #expect(try inbox.newSet().finish() == false)
        #expect(inbox.sets().isEmpty)
    }

    @Test func aDiscardedSetLeavesNothing() throws {
        let new = try inbox.newSet()
        try new.add(try picture(1), at: 0)
        new.discard()
        #expect(allFiles().isEmpty)
        // A copy that was still running when the user cancelled.
        #expect(throws: (any Error).self) { try new.add(try self.picture(2), at: 1) }
        #expect(throws: (any Error).self) { try new.finish() }
        #expect(inbox.sets().isEmpty)
    }

    // MARK: Reading and cleaning up

    @Test func takesOverOneSet() throws {
        try addSet(3, at: .now)
        let new = try inbox.newSet(at: .now - 60)
        for position in 0...1 { try new.add(try picture(position + 1), at: position) }
        _ = try new.finish()
        let sets = inbox.sets()
        #expect(try widths(sets.flatMap(\.pictures)) == [1, 2, 3])

        let target = root.appending(path: "app/pictures")
        let taken = try inbox.take(sets[0], into: target)
        #expect(try widths(taken) == [1, 2])
        // Only the pictures are there, so nothing is left once the caller deleted them.
        #expect(try files.contentsOfDirectory(atPath: target.path()).sorted() == taken.map(\.lastPathComponent))
        #expect(inbox.sets() == [sets[1]])
        #expect(throws: (any Error).self) { try self.inbox.take(sets[0], into: target) }
        #expect(try widths(taken) == [1, 2])

        inbox.delete(sets[1])
        inbox.delete(sets[1])
        #expect(allFiles().isEmpty)
    }

    @Test func cleansUpOldAndIncompleteSets() throws {
        let now = Date.now
        let day: TimeInterval = 24 * 60 * 60
        for age in [0.5, 2, -2] { try inbox.newSet(at: now - age * day).add(try picture(1), at: 0) }
        for (width, age) in [(2, 2.0), (3, 8), (4, -8)] { try addSet(width, at: now - age * day) }
        let other = root.appending(path: "container/shared-pictures/complete/other", directoryHint: .isDirectory)
        try files.createDirectory(at: other, withIntermediateDirectories: true)

        inbox.cleanUp(at: now)
        #expect(allFiles().count == 2)
        #expect(try widths(inbox.sets().flatMap(\.pictures)) == [2])
        #expect(!files.fileExists(atPath: other.path()))
    }

    @Test func isNotInTheBackupOfThePhone() throws {
        try addSet(1)
        let folder = root.appending(path: "container/shared-pictures")
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func recognizesAFullDisk() {
        let posix = NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))
        #expect(posix.isDiskFull)
        #expect(CocoaError(.fileWriteOutOfSpace).isDiskFull)
        #expect(NSError(domain: "other", code: 1, userInfo: [NSUnderlyingErrorKey: posix]).isDiskFull)
        #expect(!CocoaError(.fileNoSuchFile).isDiskFull)
        #expect(!NewPictureSet.Problem.notAPicture.isDiskFull)
    }
}

/// Writes the keys of an archived `UIImage`, which the Mac does not have.
@objc(PictureInboxFakeImage)
final class FakeImage: NSObject, NSSecureCoding {
    static let supportsSecureCoding = true
    let picture: Data?
    let orientation: Int

    init(_ picture: Data?, _ orientation: Int) {
        self.picture = picture
        self.orientation = orientation
    }

    init?(coder: NSCoder) { nil }

    func encode(with coder: NSCoder) {
        coder.encode(picture as NSData?, forKey: "UIImageData")
        coder.encode(orientation, forKey: "UIImageOrientation")
        coder.encode("more", forKey: "UIImageAccessibilityLabel")
    }
}
