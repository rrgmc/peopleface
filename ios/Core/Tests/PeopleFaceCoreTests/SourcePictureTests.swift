import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import PeopleFaceCore

struct SourcePictureTests {
    private let red = RGB(red: 255, green: 0, blue: 0)
    private let green = RGB(red: 0, green: 255, blue: 0)
    private let blue = RGB(red: 0, green: 0, blue: 255)
    private let white = RGB(red: 255, green: 255, blue: 255)

    /// Red and green above blue and white, each a quarter of the picture.
    private func quarters(_ width: Int, _ height: Int) throws -> CGImage {
        try drawn(width, height) { context in
            let w = Double(width) / 2, h = Double(height) / 2
            context.fill(CGRect(x: 0, y: 0, width: w, height: h), 1, 0, 0)
            context.fill(CGRect(x: w, y: 0, width: w, height: h), 0, 1, 0)
            context.fill(CGRect(x: 0, y: h, width: w, height: h), 0, 0, 1)
            context.fill(CGRect(x: w, y: h, width: w, height: h), 1, 1, 1)
        }
    }

    // MARK: Decoding

    /// What the stored quarters R G / B W must look like, read from the top left, for each EXIF value.
    @Test(arguments: [
        (1, "RGBW"), (2, "GRWB"), (3, "WBGR"), (4, "BWRG"), (5, "RBGW"), (6, "BRWG"), (7, "WGBR"), (8, "GWRB"),
    ], [1000, 100])
    func orientationIsApplied(_ orientation: (value: Int, expected: String), maxSide: Int) async throws {
        let data = try encoded(quarters(320, 160), [kCGImagePropertyOrientation: orientation.value])
        let picture = try await SourcePicture.decode(data, maxSide: maxSide)

        let long = maxSide == 1000 ? 320 : 100
        let isTurned = orientation.value >= 5
        #expect(picture.width == (isTurned ? long / 2 : long))
        #expect(picture.height == (isTurned ? long : long / 2))
        let colors: [Character: RGB] = ["R": red, "G": green, "B": blue, "W": white]
        for (index, letter) in orientation.expected.enumerated() {
            let x = picture.width * (index % 2 == 0 ? 1 : 3) / 4
            let y = picture.height * (index / 2 == 0 ? 1 : 3) / 4
            let pixel = try picture.cgImage.pixel(x, y)
            #expect(pixel.isNear(colors[letter]!), "quarter \(index) is \(pixel)")
        }
    }

    @Test func largePhotoIsMadeSmaller() async throws {
        let folder = try TemporaryFolder()
        // 48 MP, as the main camera of an iPhone.
        try encoded(quarters(8064, 6048)).write(to: folder.file("photo.jpg"))
        let picture = try await SourcePicture.decode(folder.file("photo.jpg"))
        #expect(picture.width == 2048 && picture.height == 1536)
        #expect(try picture.cgImage.pixel(2047, 0).isNear(green))
    }

    @Test func smallPictureKeepsItsSize() async throws {
        let picture = try await SourcePicture.decode(Shared.testData.appending(path: "pictures/0.jpg"))
        #expect(picture.width == 512 && picture.height == 512)
    }

    @Test func wideColorsBecomeSRGB() async throws {
        let p3 = try drawn(64, 64, space: CGColorSpace.displayP3) {
            $0.fill(CGRect(x: 0, y: 0, width: 64, height: 64), 0.8, 0.4, 0.2)
        }
        let picture = try await SourcePicture.decode(encoded(p3, as: .png))
        #expect(picture.cgImage.colorSpace?.name == CGColorSpace.sRGB)
        // Display P3 (0.8, 0.4, 0.2), calculated with the matrices of both color spaces.
        let expected = RGB(red: 219, green: 94, blue: 31)
        #expect(try picture.cgImage.pixel(32, 32).isNear(expected, within: 2))
        let stored = try await StoredPicture(picture.facePictures(CropMath.defaultCrop(imageWidth: 64, imageHeight: 64)).image)
        #expect(try stored.image.pixel(20, 20).isNear(expected))
        #expect((stored.properties[kCGImagePropertyProfileName] as? String)?.contains("sRGB") == true)
    }

    @Test func transparentPartsBecomeBlack() async throws {
        let image = try drawn(64, 64, alpha: .premultipliedLast) {
            $0.fill(CGRect(x: 0, y: 0, width: 32, height: 64), 1, 0, 0)
        }
        let picture = try await SourcePicture.decode(encoded(image, as: .png))
        #expect(try picture.cgImage.pixel(10, 10).isNear(red))
        #expect(try picture.cgImage.pixel(50, 10).isNear(RGB(red: 0, green: 0, blue: 0)))
    }

    @Test func otherFilesAreRefused() async throws {
        for data in [Data(), Data("not a picture".utf8), try Shared.picture("0").prefix(300)] {
            await #expect(throws: PictureError.unreadable) { try await SourcePicture.decode(data) }
        }
        await #expect(throws: PictureError.unreadable) {
            try await SourcePicture.decode(Shared.testData.appending(path: "missing.jpg"))
        }
    }

    // MARK: Output

    @Test func cropHasTheRightPixelsAndSizes() async throws {
        // A white square in a black picture. Cutting exactly it out leaves no black, not even at the edges.
        let picture = SourcePicture(cgImage: try drawn(2048, 1536) {
            $0.fill(CGRect(x: 100, y: 200, width: 700, height: 700), 1, 1, 1)
        })
        let crop = Box(left: 100.3, top: 199.6, right: 800.3, bottom: 899.6)
        let faces = try await picture.facePictures(crop)
        let icon = try await picture.groupIcon(crop)
        for (data, side) in [(faces.image, 512), (faces.thumb, 192), (icon, 192)] {
            let stored = try StoredPicture(data)
            #expect(stored.size == [side, side])
            for (x, y) in [(0, 0), (side - 1, 0), (0, side - 1), (side - 1, side - 1), (side / 2, side / 2)] {
                #expect(try stored.image.pixel(x, y).isNear(white))
            }
        }
    }

    @Test func cropIsUpright() async throws {
        let picture = SourcePicture(cgImage: try quarters(1200, 1200))
        let data = try await picture.facePictures(Box(left: 300, top: 300, right: 900, bottom: 900)).image
        let image = try StoredPicture(data).image
        #expect(try image.pixel(100, 100).isNear(red))
        #expect(try image.pixel(400, 100).isNear(green))
        #expect(try image.pixel(100, 400).isNear(blue))
        #expect(try image.pixel(400, 400).isNear(white))
    }

    @Test func smallCropIsNotMadeLarger() async throws {
        let picture = SourcePicture(cgImage: try quarters(1000, 800))
        let small = try await picture.facePictures(Box(left: 10, top: 10, right: 58, bottom: 58))
        #expect(try StoredPicture(small.image).size == [48, 48])
        #expect(try StoredPicture(small.thumb).size == [48, 48])
        let medium = try await picture.facePictures(Box(left: 10, top: 10, right: 310, bottom: 310))
        #expect(try StoredPicture(medium.image).size == [300, 300])
        #expect(try StoredPicture(medium.thumb).size == [192, 192])
    }

    @Test func cropOutsideThePictureIsCutOff() async throws {
        let picture = SourcePicture(cgImage: try quarters(100, 80))
        let data = try await picture.facePictures(Box(left: 60, top: -20, right: 160, bottom: 80)).image
        #expect(try StoredPicture(data).size == [40, 80])
    }

    @Test func largestPicturesAreWithinTheLimitsOfGroupFiles() async throws {
        let picture = SourcePicture(cgImage: try noise(512, 512))
        let faces = try await picture.facePictures(Box(left: 0, top: 0, right: 512, bottom: 512))
        #expect(try StoredPicture(faces.image).size == [512, 512])
        #expect(faces.image.count <= 1024 * 1024)
        // Not made smaller, so the thumbnail has the noise too.
        let thumb = try await picture.groupIcon(Box(left: 0, top: 0, right: 192, bottom: 192))
        #expect(try StoredPicture(thumb).size == [192, 192])
        #expect(thumb.count <= 256 * 1024)
    }

    @Test func metadataIsNotKept() async throws {
        let data = try encoded(quarters(400, 400), [
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 12.5, kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: 45.5, kCGImagePropertyGPSLongitudeRef: "E",
            ],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "Example camera"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "Example comment"],
        ])
        #expect(try StoredPicture(data).properties[kCGImagePropertyGPSDictionary] != nil)

        let picture = try await SourcePicture.decode(data)
        let crop = CropMath.defaultCrop(imageWidth: 400, imageHeight: 400)
        let faces = try await picture.facePictures(crop)
        for output in [faces.image, faces.thumb, try await picture.groupIcon(crop), try picture.jpeg(quality: 0.9)] {
            let properties = try StoredPicture(output).properties
            #expect(properties[kCGImagePropertyGPSDictionary] == nil)
            let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
            #expect(tiff?[kCGImagePropertyTIFFModel] == nil)
            let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
            #expect(exif?[kCGImagePropertyExifUserComment] == nil)
        }
    }

    // MARK: Cancellation

    @Test func cancelledWorkStops() async throws {
        let data = try Shared.picture("0")
        let picture = try await SourcePicture.decode(data)
        let recent = RecentPhotos(folder: try TemporaryFolder().file("recent"))
        let crop = CropMath.defaultCrop(imageWidth: 512, imageHeight: 512)
        let work: [@Sendable () async throws -> Void] = [
            { _ = try await SourcePicture.decode(data) },
            { _ = try await picture.facePictures(crop) },
            { _ = try await picture.groupIcon(crop) },
            { _ = try await VisionFaceDetector().faces(in: picture) },
            { _ = try await FixedFaceDetector([]).faces(in: picture) },
            { _ = try await recent.add(picture) },
        ]
        for step in work {
            let task = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                try await step()
            }
            await #expect(throws: CancellationError.self) { try await task.value }
        }
        #expect(recent.list().isEmpty)
    }
}
