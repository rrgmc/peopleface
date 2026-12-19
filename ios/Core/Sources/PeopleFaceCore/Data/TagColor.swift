import Foundation

/// The background color of a tag, from the signed ARGB number in the database and the group file.
public struct TagColor: Equatable, Sendable {
    /// From 0 to 1, in sRGB.
    public let red, green, blue, alpha: Double

    public init(_ argb: Int32) {
        let bits = UInt32(bitPattern: argb)
        func part(_ shift: UInt32) -> Double { Double((bits >> shift) & 0xFF) / 255 }
        (alpha, red, green, blue) = (part(24), part(16), part(8), part(0))
    }

    /// Whether black text reads better on it than white text. Android uses the same limit.
    public var needsDarkText: Bool {
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue) > 0.5
    }
}
