import PeopleFaceCore
import SwiftUI

/// A small colored label with the name of a tag, in black or white text, whichever reads better.
struct TagChip: View {
    let name: String
    let color: TagColor
    /// For a label over a picture: lower, and with a border in the color of a list row.
    var isCompact = false

    init(_ tag: TagRecord) {
        name = tag.name
        color = TagColor(tag.color)
    }

    init(name: String, color: Int32, isCompact: Bool = false) {
        self.name = name
        self.color = TagColor(color)
        self.isCompact = isCompact
    }

    var body: some View {
        Text(name)
            .font(.caption2.bold())
            .lineLimit(1)
            .foregroundStyle(color.needsDarkText ? .black : .white)
            .padding(.horizontal, isCompact ? 4 : 6)
            .padding(.vertical, isCompact ? 0 : 2)
            .background(Color(color), in: .rect(cornerRadius: 4))
            .padding(isCompact ? 1.5 : 0)
            .background(isCompact ? Color(.secondarySystemGroupedBackground) : .clear, in: .rect(cornerRadius: 5))
    }
}

extension Color {
    init(_ color: TagColor) {
        self.init(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha)
    }
}
