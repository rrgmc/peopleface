import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The content of a PDF of a group's faces and names, for people without the app. It has no place for notes, so
/// they can never be in the PDF.
public struct FaceSheet: Equatable, Sendable {
    public struct Tag: Equatable, Sendable {
        public var name: String
        /// ARGB in a signed 32-bit integer, as in the database.
        public var color: Int32

        public init(name: String, color: Int32) {
            self.name = name
            self.color = color
        }
    }

    public struct Person: Equatable, Sendable {
        public var name: String
        public var role: Role
        public var isPlaceholder: Bool
        /// A picture file, such as the JPEG in the database. Without one, a figure is drawn.
        public var thumb: Data?
        /// Shown on the face.
        public var tag: Tag?

        public init(name: String, role: Role, isPlaceholder: Bool = false, thumb: Data? = nil, tag: Tag? = nil) {
            self.name = name
            self.role = role
            self.isPlaceholder = isPlaceholder
            self.thumb = thumb
            self.tag = tag
        }
    }

    /// People shown together on the sheet.
    public struct Section: Equatable, Sendable {
        /// May be blank.
        public var title: String
        /// Shown beside the title.
        public var tag: Tag?
        public var people: [Person]

        public init(title: String, tag: Tag? = nil, people: [Person]) {
            self.title = title
            self.tag = tag
            self.people = people
        }
    }

    public var title: String
    /// Those without people are left out of the PDF.
    public var sections: [Section]

    public init(title: String, sections: [Section]) {
        self.title = title
        self.sections = sections
    }

    /// The sheet of a group, in the order of the group screen: first the people who are alone in their family,
    /// sorted by name under `individualsTitle`, then the other families. `families` and `people` are those of the
    /// group, in the order of the queries.
    public init(groupName: String, individualsTitle: String, families: [FamilyRecord], people: [PersonRow]) {
        let members = Dictionary(grouping: people) { $0.person.familyId }
        let individuals = families.compactMap { family in
            members[family.id].flatMap { $0.count == 1 ? $0[0] : nil }
        }
        .sortedByName { $0.person.name }

        title = groupName
        sections = [Section(title: individualsTitle, people: individuals.map { Person($0, tag: Tag($0)) })]
        for family in families {
            guard let rows = members[family.id], rows.count > 1 else { continue }
            sections.append(Section(title: family.name, tag: Tag(rows[0]), people: rows.map { Person($0, tag: nil) }))
        }
    }
}

extension FaceSheet.Tag {
    fileprivate init?(_ row: PersonRow) {
        guard let name = row.tagName, let color = row.tagColor else { return nil }
        self.init(name: name, color: color)
    }
}

extension FaceSheet.Person {
    fileprivate init(_ row: PersonRow, tag: FaceSheet.Tag?) {
        self.init(
            name: row.person.name, role: row.person.role, isPlaceholder: row.person.isPlaceholder, thumb: row.thumb,
            tag: tag)
    }
}

extension AppDatabase {
    /// Writes the group as a PDF of faces and names to `url`, replacing a file that is there. `individualsTitle`
    /// is the heading of the people who are alone in their family, in the language of the app.
    public func writeFaceSheet(groupId: Int64, individualsTitle: String, to url: URL) async throws(DatabaseFileError) {
        try await inBackground { [self] in
            let sheet = try queue.read { db in
                guard let group = try Queries.group(db, id: groupId) else { throw CocoaError(.fileNoSuchFile) }
                return try FaceSheet(
                    groupName: group.name, individualsTitle: individualsTitle,
                    families: Queries.families(db, groupId: groupId), people: Queries.personRows(db, groupId: groupId))
            }
            try sheet.pdf().write(to: url, options: .atomic)
        }
    }
}

// MARK: - Drawing

extension FaceSheet {
    /// Draws the PDF. This takes a moment for a large group, so do not call it on the main actor.
    public func pdf() throws -> Data {
        let data = NSMutableData()
        var pageBox = CGRect(x: 0, y: 0, width: SheetSize.pageWidth, height: SheetSize.pageHeight)
        guard let consumer = CGDataConsumer(data: data),
            let context = CGContext(consumer: consumer, mediaBox: &pageBox, nil)
        else { throw CocoaError(.fileWriteUnknown) }

        let pages = Dictionary(grouping: layoutSheet(sections.map(\.people.count)), by: \.page)
        // A group without people still has a page with its name.
        for number in 0...(pages.keys.max() ?? 0) {
            // Frees the pictures of each page before the next one.
            autoreleasepool {
                context.beginPDFPage(nil)
                // PDF measures from the bottom left corner, and the layout from the top left one.
                context.translateBy(x: 0, y: SheetSize.pageHeight)
                context.scaleBy(x: 1, y: -1)
                let page = SheetPage(context: context)
                if number == 0 { page.drawHeader(title) }
                for row in pages[number] ?? [] { page.drawRow(row, of: sections[row.family]) }
                context.endPDFPage()
            }
        }
        context.closePDF()
        return data as Data
    }
}

/// Draws on one page, with y going down from the top.
private struct SheetPage {
    let context: CGContext

    private static let avatar: CGFloat = 64
    private static let black = color(0x000000)
    private static let white = color(0xFFFFFF)
    private static let background = color(0xF3F1EC)
    private static let figureBackground = color(0xDDD9CF)
    private static let figure = color(0x8A8478)
    private static let placeholderText = color(0x666666)

    func drawHeader(_ name: String) {
        let width = SheetSize.pageWidth - 2 * SheetSize.margin
        guard let line = SheetText(size: 22, style: .bold).line(name, width: width) else { return }
        draw(line, x: SheetSize.margin, baseline: SheetSize.margin + 22)
    }

    func drawRow(_ row: SheetRow, of section: FaceSheet.Section) {
        // A light box tells families on the same line apart.
        fill(
            CGRect(x: row.x + 2, y: row.y, width: row.width - 4, height: row.height - 2), radius: 6,
            color: Self.background)
        if row.hasTitle { drawTitle(row, of: section) }
        let facesTop = row.y + row.height - SheetSize.cellHeight
        for (column, person) in section.people[row.people].enumerated() {
            drawPerson(person, x: row.x + CGFloat(column) * SheetSize.cellWidth, top: facesTop)
        }
    }

    private func drawTitle(_ row: SheetRow, of section: FaceSheet.Section) {
        var left = row.x + 8
        var available = row.width - 16
        let width = section.tag == nil ? available : available * 0.6
        if let title = SheetText(size: 11, style: .bold).line(section.title, width: width) {
            draw(title, x: left, baseline: row.y + 14)
            left += title.width + 6
            available -= title.width + 6
        }
        if let tag = section.tag { drawTag(tag, top: row.y + 4.5, maxWidth: available) { _ in left } }
    }

    /// Draws the tag at most `maxWidth` wide. `x` gives its left edge for its width.
    private func drawTag(_ tag: FaceSheet.Tag, top: CGFloat, maxWidth: CGFloat, x: (CGFloat) -> CGFloat) {
        let argb = UInt32(bitPattern: tag.color)
        // Black or white, whichever reads better, as in the Android app.
        let textColor = luminance(argb) > 0.5 ? Self.black : Self.white
        let line = SheetText(size: 8, style: .bold, color: textColor).line(tag.name, width: maxWidth - 8)
        let width = (line?.width ?? 0) + 8
        let left = x(width)
        fill(
            CGRect(x: left, y: top, width: width, height: 12), radius: 3,
            color: color(argb, alpha: CGFloat(argb >> 24) / 255))
        if let line { draw(line, x: left + 4, baseline: top + 9) }
    }

    private func drawPerson(_ person: FaceSheet.Person, x: CGFloat, top: CGFloat) {
        let centerX = x + SheetSize.cellWidth / 2
        let circle = CGRect(x: centerX - Self.avatar / 2, y: top + 2, width: Self.avatar, height: Self.avatar)
        if let face = person.thumb.flatMap(squareFace) {
            drawFace(face, in: circle)
        } else {
            drawFigure(in: circle, role: person.role)
        }
        if let tag = person.tag {
            drawTag(tag, top: circle.maxY - 9, maxWidth: SheetSize.cellWidth - 8) { centerX - $0 / 2 }
        }

        let text = person.isPlaceholder
            ? SheetText(size: 10, style: .italic, color: Self.placeholderText) : SheetText(size: 10, style: .regular)
        for (number, line) in text.lines(person.name, width: SheetSize.cellWidth - 8, limit: 2).enumerated() {
            draw(line, x: centerX - line.width / 2, baseline: circle.maxY + 14.5 + CGFloat(number) * 11.75)
        }
    }

    private func drawFace(_ image: CGImage, in circle: CGRect) {
        context.saveGState()
        context.addEllipse(in: circle)
        context.clip()
        // Pictures are drawn upwards, so turn this part of the page back.
        context.translateBy(x: circle.minX, y: circle.maxY)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(origin: .zero, size: circle.size))
        context.restoreGState()
    }

    /// Head and shoulders for people without a photo, smaller for children as in the app.
    private func drawFigure(in circle: CGRect, role: Role) {
        context.setFillColor(Self.figureBackground)
        context.fillEllipse(in: circle)
        let size = circle.width * (role == .child ? 0.42 : 0.6)
        let bottom = circle.midY + circle.height * 0.24
        let radius = size * 0.22
        context.setFillColor(Self.figure)
        context.fillEllipse(
            in: CGRect(
                x: circle.midX - radius, y: bottom - size * 0.6 - radius, width: 2 * radius, height: 2 * radius))
        fill(
            CGRect(x: circle.midX - size * 0.42, y: bottom - size * 0.32, width: size * 0.84, height: size * 0.32),
            radius: size * 0.16, color: Self.figure)
    }

    private func fill(_ rect: CGRect, radius: CGFloat, color: CGColor) {
        // Core Graphics stops the app when the corners do not fit.
        let radius = min(radius, rect.width / 2, rect.height / 2)
        context.setFillColor(color)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.fillPath()
    }

    private func draw(_ line: SheetLine, x: CGFloat, baseline: CGFloat) {
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: x, y: baseline)
        CTLineDraw(line.line, context)
    }
}

private struct SheetLine {
    let line: CTLine
    /// Without spaces at the end.
    let width: CGFloat

    init(_ line: CTLine) {
        self.line = line
        width = CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line)
    }
}

/// Text in the system font. Core Text takes the characters that font lacks from other fonts of the system.
private struct SheetText {
    enum Style { case regular, bold, italic }

    let attributes: [NSAttributedString.Key: Any]

    init(size: CGFloat, style: Style, color: CGColor = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)) {
        var font = CTFontCreateUIFontForLanguage(style == .bold ? .emphasizedSystem : .system, size, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        if style == .italic {
            font = CTFontCreateCopyWithSymbolicTraits(font, size, nil, .traitItalic, .traitItalic) ?? font
        }
        attributes = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
    }

    /// `text` on one line, cut with "…" when it is wider than `width`. Nil when nothing is left to draw.
    func line(_ text: String, width: CGFloat) -> SheetLine? {
        lines(text, width: width, limit: 1).first
    }

    /// `text` on at most `limit` lines. The last one is cut with "…" when there is more.
    func lines(_ text: String, width: CGFloat, limit: Int) -> [SheetLine] {
        // The apps write names without line breaks, but a received group may have them.
        let text = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        let string = NSAttributedString(string: text, attributes: attributes)
        let typesetter = CTTypesetterCreateWithAttributedString(string)
        var lines: [SheetLine] = []
        var start = 0
        while start < string.length {
            if lines.count == limit - 1 {
                let rest = SheetLine(CTTypesetterCreateLine(typesetter, CFRange(location: start, length: 0)))
                if rest.width <= width {
                    lines.append(rest)
                } else {
                    let dots = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributes))
                    let cut = CTLineCreateTruncatedLine(rest.line, max(0, width), .end, dots)
                    if let cut { lines.append(SheetLine(cut)) }
                }
                break
            }
            let count = max(1, CTTypesetterSuggestLineBreak(typesetter, start, width))
            lines.append(SheetLine(CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count))))
            start += count
        }
        return lines
    }
}

private func color(_ rgb: UInt32, alpha: CGFloat = 1) -> CGColor {
    func part(_ shift: UInt32) -> CGFloat { CGFloat((rgb >> shift) & 0xFF) / 255 }
    return CGColor(srgbRed: part(16), green: part(8), blue: part(0), alpha: alpha)
}

/// How bright a color looks, from 0 to 1 (WCAG relative luminance, as Android's `Color.luminance`).
private func luminance(_ rgb: UInt32) -> Double {
    func part(_ shift: UInt32) -> Double {
        let value = Double((rgb >> shift) & 0xFF) / 255
        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * part(16) + 0.7152 * part(8) + 0.0722 * part(0)
}

/// The middle square of the picture as a new JPEG, or nil if it cannot be read. The original file is not put in
/// the PDF, because it could carry more than the face, such as where the photo was taken. A JPEG keeps the PDF
/// small, and only the one being drawn is decoded.
private func squareFace(_ data: Data) -> CGImage? {
    let maxSide = 192 // pixels, as the thumbnails of the apps
    let options = [kCGImageSourceShouldCache: false] as CFDictionary
    guard let source = CGImageSourceCreateWithData(data as CFData, options),
        let image = CGImageSourceCreateImageAtIndex(source, 0, options)
    else { return nil }
    let side = min(image.width, image.height, maxSide)
    guard side > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
        let bitmap = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    let scale = CGFloat(side) / CGFloat(min(image.width, image.height))
    let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
    bitmap.interpolationQuality = .high
    bitmap.draw(
        image,
        in: CGRect(
            x: (CGFloat(side) - size.width) / 2, y: (CGFloat(side) - size.height) / 2, width: size.width,
            height: size.height))

    let jpeg = NSMutableData()
    guard let square = bitmap.makeImage(),
        let target = CGImageDestinationCreateWithData(jpeg, UTType.jpeg.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(target, square, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    guard CGImageDestinationFinalize(target), let provider = CGDataProvider(data: jpeg) else { return nil }
    return CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
}
