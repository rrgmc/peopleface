import CoreGraphics

/// Sizes of the face sheet in points (1/72 inch): an A4 page with `columns` faces across.
enum SheetSize {
    static let pageWidth: CGFloat = 595
    static let pageHeight: CGFloat = 842
    static let margin: CGFloat = 36
    static let columns = 6
    static let cellWidth = (pageWidth - 2 * margin) / CGFloat(columns)
    static let cellHeight: CGFloat = 100

    /// Room above a family's faces for its name and tag.
    static let titleHeight: CGFloat = 20
    static let gap: CGFloat = 10

    /// Room on the first page for the group's name.
    static let headerHeight: CGFloat = 44
}

/// The faces `people` of family `family`, side by side. `x` and `y` are the top left corner, measured from the
/// top left corner of the page.
struct SheetRow: Equatable {
    var page: Int
    var x: CGFloat
    var y: CGFloat
    var family: Int
    var people: Range<Int>

    /// Only a family's first row has its name above the faces.
    var hasTitle: Bool { people.lowerBound == 0 }
    var width: CGFloat { CGFloat(people.count) * SheetSize.cellWidth }
    var height: CGFloat { SheetSize.cellHeight + (hasTitle ? SheetSize.titleHeight : 0) }
}

/// Places families, given by their `sizes` (number of people), in reading order. Small families share a line
/// when they fit; a family with more people than fit across continues on the next lines. Empty ones are left out.
func layoutSheet(_ sizes: [Int]) -> [SheetRow] {
    var rows: [SheetRow] = []
    let bottom = SheetSize.pageHeight - SheetSize.margin
    let lineHeight = SheetSize.titleHeight + SheetSize.cellHeight
    var page = 0
    var y = SheetSize.margin + SheetSize.headerHeight
    var usedColumns = 0 // of the line at y

    for (family, size) in sizes.enumerated() where size > 0 {
        if usedColumns == 0 || usedColumns + size > SheetSize.columns {
            if usedColumns > 0 { y += lineHeight + SheetSize.gap }
            usedColumns = 0
            if y + lineHeight > bottom {
                page += 1
                y = SheetSize.margin
            }
        }
        var first = 0
        while first < size {
            let last = min(size, first + SheetSize.columns)
            if first > 0 && y + SheetSize.cellHeight > bottom {
                page += 1
                y = SheetSize.margin
            }
            let x = SheetSize.margin + CGFloat(usedColumns) * SheetSize.cellWidth
            let row = SheetRow(page: page, x: x, y: y, family: family, people: first..<last)
            rows.append(row)
            if size > SheetSize.columns {
                // Nothing goes beside a family of several lines.
                y += row.height + (last == size ? SheetSize.gap : 0)
            } else {
                usedColumns += size
            }
            first = last
        }
    }
    return rows
}
