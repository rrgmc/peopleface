import Foundation

/// A rectangle in the pixels of a picture. As on Android, `top` is smaller than `bottom`: y grows downwards from
/// the top left corner.
public struct Box: Hashable, Sendable {
    public var left: Double
    public var top: Double
    public var right: Double
    public var bottom: Double

    public init(left: Double, top: Double, right: Double, bottom: Double) {
        self.left = left
        self.top = top
        self.right = right
        self.bottom = bottom
    }

    public var width: Double { right - left }
    public var height: Double { bottom - top }
    public var centerX: Double { (left + right) / 2 }
    public var centerY: Double { (top + bottom) / 2 }

    public func contains(x: Double, y: Double) -> Bool {
        x >= left && x <= right && y >= top && y <= bottom
    }

    public func offset(dx: Double, dy: Double) -> Box {
        Box(left: left + dx, top: top + dy, right: right + dx, bottom: bottom + dy)
    }
}

/// Where the square that cuts out a face goes. The results always lie inside the picture.
public enum CropMath {
    // `faceScale` and `downShift` are the Android values, tuned for the face boxes of ML Kit. Vision's boxes differ,
    // so check both on real photos. They are not changed here, because nothing was measured yet.

    /// How much wider than the detected face the crop is, to include hair, chin and a bit of shoulders.
    public static let faceScale = 1.9

    /// Moves the crop centre down a little (fraction of face height): faces sit better slightly above centre.
    public static let downShift = 0.12

    public static let minSize = 48.0

    /// Turns a detected face into a square head-and-shoulders crop.
    public static func faceToCrop(_ face: Box, imageWidth: Int, imageHeight: Int) -> Box {
        fitSquare(
            centerX: face.centerX, centerY: face.centerY + face.height * downShift,
            size: max(face.width, face.height) * faceScale, imageWidth: imageWidth, imageHeight: imageHeight)
    }

    /// Default crop when no face was found: a centred square covering 60% of the short side.
    public static func defaultCrop(imageWidth: Int, imageHeight: Int) -> Box {
        fitSquare(
            centerX: Double(imageWidth) / 2, centerY: Double(imageHeight) / 2,
            size: Double(min(imageWidth, imageHeight)) * 0.6, imageWidth: imageWidth, imageHeight: imageHeight)
    }

    /// Square of `size` around a centre, shrunk to fit and shifted to stay inside the picture.
    public static func fitSquare(
        centerX: Double, centerY: Double, size: Double, imageWidth: Int, imageHeight: Int
    ) -> Box {
        let shortSide = Double(min(imageWidth, imageHeight))
        let side = size.clamped(min(minSize, shortSide), shortSide)
        let left = (centerX - side / 2).clamped(0, Double(imageWidth) - side)
        let top = (centerY - side / 2).clamped(0, Double(imageHeight) - side)
        return Box(left: left, top: top, right: left + side, bottom: top + side)
    }

    /// Moves `crop`, stopping at the borders of the picture.
    public static func move(_ crop: Box, dx: Double, dy: Double, imageWidth: Int, imageHeight: Int) -> Box {
        crop.offset(
            dx: dx.clamped(-crop.left, Double(imageWidth) - crop.right),
            dy: dy.clamped(-crop.top, Double(imageHeight) - crop.bottom))
    }

    /// Resizes the square `crop` around its centre, so that a corner dragged to (`x`, `y`) follows the finger.
    public static func resize(_ crop: Box, toX x: Double, y: Double, imageWidth: Int, imageHeight: Int) -> Box {
        let half = max(abs(x - crop.centerX), abs(y - crop.centerY))
        return fitSquare(
            centerX: crop.centerX, centerY: crop.centerY, size: half * 2,
            imageWidth: imageWidth, imageHeight: imageHeight)
    }

    /// Sample size (power of two) so that the longest side of the decoded picture is about `maxSide` or more.
    public static func sampleSize(width: Int, height: Int, maxSide: Int) -> Int {
        var sample = 1
        while max(width, height) / (sample * 2) >= maxSide { sample *= 2 }
        return sample
    }
}

extension Double {
    /// Unlike a range, this accepts an upper limit that rounding made a little smaller than the lower one.
    func clamped(_ lower: Double, _ upper: Double) -> Double { Swift.max(lower, Swift.min(self, upper)) }
}
