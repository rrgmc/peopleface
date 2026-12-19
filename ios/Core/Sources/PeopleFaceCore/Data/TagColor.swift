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

    /// The colors that a tag can have, in the order of the Android app.
    public static let choices: [Int32] = [
        0xFFE53935, 0xFFFB8C00, 0xFFFDD835, 0xFF43A047, 0xFF00897B, 0xFF1E88E5,
        0xFF3949AB, 0xFF8E24AA, 0xFFD81B60, 0xFF6D4C41, 0xFF757575, 0xFF212121,
    ].map { (argb: UInt32) in Int32(bitPattern: argb) }

    /// The first color that no tag has yet, while there is one.
    public static func next(after tags: [TagRecord]) -> Int32 {
        choices.first { color in !tags.contains { $0.color == color } } ?? choices[0]
    }
}

extension TagRecord {
    /// Tags are meant to be short.
    public static let maxNameLength = 12

    /// What is left of a name that is too long.
    public static func shortened(_ name: String) -> String { name.prefix(utf16Count: maxNameLength) }
}
