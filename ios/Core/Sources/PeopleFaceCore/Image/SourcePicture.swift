import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum PictureError: Error {
    /// The file is not a picture that iOS can read, or it is damaged.
    case unreadable
    /// There was not enough memory, or the JPEG could not be written.
    case failed
}

/// The two JPEGs stored for one photo of a person.
public struct FacePictures: Hashable, Sendable {
    public let image: Data
    public let thumb: Data
}

/// A picture that faces are cut from: upright, in sRGB, and small enough to keep in memory.
///
/// The async functions work outside the main actor. They throw `CancellationError` when their task is
/// cancelled; one step of the system, such as decoding, always finishes first.
public struct SourcePicture: Sendable {
    /// Longest side of the picture kept in memory while cropping.
    public static let maxSide = 2048
    /// Side of the stored face picture. Group files allow no more than this.
    public static let imageSide = 512
    /// Side of the stored thumbnail, and of a group icon.
    public static let thumbSide = 192

    /// The pixels, to show on screen. They need no orientation.
    public let cgImage: CGImage
    public var width: Int { cgImage.width }
    public var height: Int { cgImage.height }

    init(cgImage: CGImage) {
        self.cgImage = cgImage
    }

    // MARK: Decoding

    /// Decodes the picture at `url`, made smaller so that no side is longer than `maxSide`.
    public static func decode(_ url: URL, maxSide: Int = maxSide) async throws -> SourcePicture {
        try Task.checkCancellation()
        // Without the cache, only the small copy made below stays in memory.
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { throw PictureError.unreadable }
        return try decode(source, maxSide: maxSide)
    }

    /// Decodes a picture that is in memory, such as one from the camera. Prefer a file for large pictures.
    public static func decode(_ data: Data, maxSide: Int = maxSide) async throws -> SourcePicture {
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithData(
            data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { throw PictureError.unreadable }
        return try decode(source, maxSide: maxSide)
    }

    private static func decode(_ source: CGImageSource, maxSide: Int) throws -> SourcePicture {
        try autoreleasepool {
            // ImageIO makes the picture smaller while decoding, so a 48 MP photo is never whole in memory.
            let options = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,  // applies the orientation
                kCGImageSourceThumbnailMaxPixelSize: maxSide,
                kCGImageSourceShouldCacheImmediately: true,
            ] as CFDictionary
            let index = CGImageSourceGetPrimaryImageIndex(source)
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options) else {
                throw PictureError.unreadable
            }
            try Task.checkCancellation()
            return SourcePicture(cgImage: try draw(image, width: image.width, height: image.height))
        }
    }

    // MARK: Output

    /// Cuts `crop` out, for `Photo.image` and `Photo.thumb`. A small crop is not made larger.
    public func facePictures(_ crop: Box) async throws -> FacePictures {
        try Task.checkCancellation()
        let cut = try cut(crop)
        let image = try Self.jpeg(Self.scaledDown(cut, to: Self.imageSide), quality: 0.88)
        try Task.checkCancellation()
        return FacePictures(image: image, thumb: try Self.thumb(cut))
    }

    /// Cuts `crop` out as the icon of a group.
    public func groupIcon(_ crop: Box) async throws -> Data {
        try Task.checkCancellation()
        return try Self.thumb(cut(crop))
    }

    /// The whole picture as a JPEG.
    func jpeg(quality: Double) throws -> Data {
        try Self.jpeg(cgImage, quality: quality)
    }

    private func cut(_ crop: Box) throws -> CGImage {
        let left = crop.left.rounded().clamped(0, Double(width - 1))
        let top = crop.top.rounded().clamped(0, Double(height - 1))
        let rect = CGRect(
            x: left, y: top,
            width: crop.width.rounded().clamped(1, Double(width) - left),
            height: crop.height.rounded().clamped(1, Double(height) - top))
        guard let cut = cgImage.cropping(to: rect) else { throw PictureError.failed }
        return cut
    }

    private static func thumb(_ cut: CGImage) throws -> Data {
        try jpeg(scaledDown(cut, to: thumbSide), quality: 0.82)
    }

    private static func scaledDown(_ image: CGImage, to side: Int) throws -> CGImage {
        let longest = max(image.width, image.height)
        if longest <= side { return image }
        let scale = Double(side) / Double(longest)
        return try draw(
            image, width: max(1, Int((Double(image.width) * scale).rounded())),
            height: max(1, Int((Double(image.height) * scale).rounded())))
    }

    /// Draws `image` in sRGB with 8 bits per color, at a size in pixels. Transparent parts become black, as in
    /// the JPEGs of Android.
    private static func draw(_ image: CGImage, width: Int, height: Int) throws -> CGImage {
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw PictureError.failed }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let drawn = context.makeImage() else { throw PictureError.failed }
        return drawn
    }

    /// Only the pixels are written: a `CGImage` carries no metadata of the photo, such as its location.
    private static func jpeg(_ image: CGImage, quality: Double) throws -> Data {
        try autoreleasepool {
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
            else { throw PictureError.failed }
            CGImageDestinationAddImage(
                destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { throw PictureError.failed }
            return data as Data
        }
    }
}
