import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The format of group files, for reading and writing. `GroupFile.kt` is the same on Android.
public enum GroupFile {
    public static let fileExtension = "peopleface"

    static let format = "peopleface-group"
    /// Raise it only when an older app would misread the file. That app then asks the user to update.
    static let version = 1

    static let groupEntry = "group.json"
    static let iconEntry = "icon.jpg"
    static func photoEntry(_ number: Int) -> String { "photos/\(number).jpg" }
    static func thumbEntry(_ number: Int) -> String { "thumbs/\(number).jpg" }

    // The limits of both apps. Android cannot read a database row of more than 2 MB.
    static let maxPhotoBytes = 1024 * 1024
    static let maxThumbBytes = 256 * 1024
    static let maxPictureSide = 512
    static let maxGroupBytes = 16 * 1024 * 1024
    /// In UTF-16 units, as Android counts them.
    static let maxTextLength = 100_000
    static let maxPhotos = 10_000
    static let maxFileBytes = 500 * 1024 * 1024

    /// A safe name for a file with a group: "Class 3/B" becomes "Class 3_B.peopleface".
    public static func fileName(for groupName: String, extension fileExtension: String = fileExtension) -> String {
        var name = groupName.replacing(/[\\\/:*?"<>|\p{Cc}]/, with: "_").trimmed
        while name.hasPrefix(".") { name.removeFirst() }
        while name.hasSuffix(".") { name.removeLast() }
        name = name.prefix(utf16Count: 60).trimmed
        return "\(name.isEmpty ? "group" : name).\(fileExtension)"
    }

    /// Whether a photo, thumbnail or icon is a JPEG file no larger than the app's own. Only its header is read.
    static func isSmallPicture(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.jpeg.identifier,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return false }
        return (1...maxPictureSide).contains(width) && (1...maxPictureSide).contains(height)
    }
}

/// Why a group file could not be read, added or written.
public enum GroupFileError: Error {
    /// The file is not a PeopleFace group, or it is damaged.
    case notAGroup
    /// A newer version of the app made the file, so this app must be updated first.
    case newerVersion
    /// The group to send is larger than a group file may be, or has a damaged picture. No phone could add the file.
    case cannotBeSent
    /// Something else failed, such as reading the file or a full disk.
    case failed(any Error)

    init(_ error: any Error) {
        self = error as? GroupFileError ?? .failed(error)
    }
}
