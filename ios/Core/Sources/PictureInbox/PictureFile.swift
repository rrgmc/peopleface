import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Looks at files that should be pictures. It never decodes one.
enum PictureFile {
    /// The format of the picture at `url`, or nil when it is not a picture that iOS can read.
    static func type(of url: URL) -> UTType? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
            CGImageSourceGetCount(source) > 0,
            let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }), type.conforms(to: .image)
        else { return nil }
        return type
    }

    /// Replaces the file at `url` by the picture inside it.
    ///
    /// When an app shares a `UIImage`, iOS does not give a picture but an archive of that object. The archive holds the
    /// picture as a PNG without its orientation, and the orientation apart. Throws when the file is something else.
    static func unpackImageObject(at url: URL) throws {
        let image = try autoreleasepool {
            let archive = try NSKeyedUnarchiver(forReadingFrom: Data(contentsOf: url, options: .mappedIfSafe))
            archive.setClass(ArchivedImage.self, forClassName: "UIImage")
            guard let image = archive.decodeObject(of: ArchivedImage.self, forKey: NSKeyedArchiveRootObjectKey)
            else { throw NewPictureSet.Problem.notAPicture }
            try image.data.write(to: url, options: .atomic)
            return image.orientation
        }
        if image != .up { try setOrientation(image, at: url) }
    }

    /// Writes the orientation into the file, and copies the rest as it is.
    private static func setOrientation(_ orientation: CGImagePropertyOrientation, at url: URL) throws {
        let copy = url.appendingPathExtension("new")
        defer { try? FileManager.default.removeItem(at: copy) }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let type = CGImageSourceGetType(source),
            let target = CGImageDestinationCreateWithURL(copy as CFURL, type, 1, nil)
        else { throw NewPictureSet.Problem.notAPicture }
        var problem: Unmanaged<CFError>?
        let options = [kCGImageDestinationOrientation: orientation.rawValue] as CFDictionary
        guard CGImageDestinationCopyImageSource(target, source, options, &problem) else {
            throw problem?.takeRetainedValue() ?? NewPictureSet.Problem.notAPicture
        }
        _ = try FileManager.default.replaceItemAt(url, withItemAt: copy)
    }
}

/// What is needed of an archived `UIImage`, without UIKit and without making the image.
@objc(PictureInboxArchivedImage)
final class ArchivedImage: NSObject, NSSecureCoding {
    static let supportsSecureCoding = true
    let data: Data
    let orientation: CGImagePropertyOrientation

    init?(coder: NSCoder) {
        guard let data = coder.decodeObject(of: NSData.self, forKey: "UIImageData") else { return nil }
        self.data = data as Data
        // In the order of `UIImage.Orientation`.
        let orientations: [CGImagePropertyOrientation] = [
            .up, .down, .left, .right, .upMirrored, .downMirrored, .leftMirrored, .rightMirrored,
        ]
        let number = coder.decodeInteger(forKey: "UIImageOrientation")
        orientation = orientations.indices.contains(number) ? orientations[number] : .up
    }

    func encode(with coder: NSCoder) {}
}
