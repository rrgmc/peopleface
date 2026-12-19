import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import PeopleFaceCore

// Generated pictures, and what is in a picture.

struct RGB: Equatable, CustomStringConvertible {
    var red: Int
    var green: Int
    var blue: Int
    var description: String { "(\(red), \(green), \(blue))" }

    func isNear(_ other: RGB, within tolerance: Int = 6) -> Bool {
        max(abs(red - other.red), abs(green - other.green), abs(blue - other.blue)) <= tolerance
    }
}

/// Draws a picture. As in the app, y grows downwards from the top left corner.
func drawn(
    _ width: Int, _ height: Int, space: CFString = CGColorSpace.sRGB,
    alpha: CGImageAlphaInfo = .noneSkipLast, _ draw: (CGContext) -> Void
) throws -> CGImage {
    let context = try #require(CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: space)!, bitmapInfo: alpha.rawValue))
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: 1, y: -1)
    draw(context)
    return try #require(context.makeImage())
}

extension CGContext {
    /// Fills with a color of the color space of this context.
    func fill(_ rect: CGRect, _ red: Double, _ green: Double, _ blue: Double) {
        setFillColor(CGColor(colorSpace: colorSpace!, components: [red, green, blue, 1])!)
        fill(rect)
    }
}

/// Random pixels, which make the largest JPEG there is for a size.
func noise(_ width: Int, _ height: Int) throws -> CGImage {
    var random = SystemRandomNumberGenerator()
    let bytes = Data((0..<(width * height * 4 / 8)).flatMap { _ in
        withUnsafeBytes(of: random.next()) { Array($0) }
    })
    return try #require(CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
        provider: CGDataProvider(data: bytes as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
}

func encoded(_ image: CGImage, as type: UTType = .jpeg, _ properties: [CFString: Any] = [:]) throws -> Data {
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    try #require(CGImageDestinationFinalize(destination))
    return data as Data
}

/// A stored picture, read without the code under test.
struct StoredPicture {
    let image: CGImage
    let properties: [CFString: Any]

    init(_ data: Data) throws {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        #expect(CGImageSourceGetType(source) as String? == UTType.jpeg.identifier)
        image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }

    var size: [Int] { [image.width, image.height] }
}

extension CGImage {
    /// The pixel at a position from the top left, in sRGB.
    func pixel(_ x: Int, _ y: Int) throws -> RGB {
        let cut = try #require(cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
        var bytes = [UInt8](repeating: 0, count: 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(
                data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.draw(cut, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return RGB(red: Int(bytes[0]), green: Int(bytes[1]), blue: Int(bytes[2]))
    }
}
