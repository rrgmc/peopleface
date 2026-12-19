import CoreGraphics
import Testing
@testable import PeopleFaceCore

/// The same cases and numbers as `SheetLayoutTest` of the Android app.
struct SheetLayoutTests {
    @Test func smallFamiliesShareALineUntilItIsFull() {
        let rows = layoutSheet([2, 0, 3, 4])
        #expect(rows.map(\.family) == [0, 2, 3]) // the empty one is left out
        #expect(rows[0].y == rows[1].y)
        #expect(abs(rows[0].x + rows[0].width - rows[1].x) < 0.01)
        #expect(rows[2].x == SheetSize.margin)
        #expect(rows[2].y >= rows[0].y + rows[0].height)
    }

    @Test func bigFamilyContinuesOnTheNextLinesWithOneTitle() {
        let rows = layoutSheet([14, 1])
        #expect(rows.map(\.people) == [0..<6, 6..<12, 12..<14, 0..<1])
        #expect(rows.map(\.hasTitle) == [true, false, false, true])
        #expect(rows[3].y > rows[2].y)
    }

    @Test func everybodyIsPlacedOnceInsideThePagesWithoutOverlap() {
        let sizes = [40, 3, 1, 6, 7, 2, 2, 5, 13, 4, 4, 1, 1, 1, 100, 2]
        let rows = layoutSheet(sizes)
        for (family, size) in sizes.enumerated() {
            #expect(rows.filter { $0.family == family }.flatMap { Array($0.people) } == Array(0..<size))
        }
        for row in rows {
            #expect(row.x >= SheetSize.margin)
            #expect(row.x + row.width <= SheetSize.pageWidth - SheetSize.margin + 0.01)
            #expect(row.y >= SheetSize.margin)
            #expect(row.y + row.height <= SheetSize.pageHeight - SheetSize.margin + 0.01)
        }
        for (i, a) in rows.enumerated() {
            for b in rows[(i + 1)...] where a.page == b.page {
                let apart = a.x + a.width <= b.x + 0.01 || b.x + b.width <= a.x + 0.01
                    || a.y + a.height <= b.y + 0.01 || b.y + b.height <= a.y + 0.01
                #expect(apart, "\(a) overlaps \(b)")
            }
        }
        var pages: [Int] = []
        for row in rows where pages.last != row.page { pages.append(row.page) }
        #expect(pages == Array(0...rows.last!.page))
    }

    @Test func nobodyGivesNothing() {
        #expect(layoutSheet([0]).isEmpty)
    }
}
