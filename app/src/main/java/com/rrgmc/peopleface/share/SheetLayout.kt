package com.rrgmc.peopleface.share

/** Sizes of the face sheet in points (1/72 inch): an A4 page with [COLUMNS] faces across. */
object SheetSize {
    const val PAGE_WIDTH = 595
    const val PAGE_HEIGHT = 842
    const val MARGIN = 36f
    const val COLUMNS = 6
    const val CELL_WIDTH = (PAGE_WIDTH - 2 * MARGIN) / COLUMNS
    const val CELL_HEIGHT = 100f

    /** Room above a family's faces for its name and tag. */
    const val TITLE_HEIGHT = 20f
    const val GAP = 10f

    /** Room on the first page for the group's name. */
    const val HEADER_HEIGHT = 44f
}

/** Faces [first] until [last] (exclusive) of family [family], side by side with their top left corner at x, y. */
data class SheetRow(
    val page: Int,
    val x: Float,
    val y: Float,
    val family: Int,
    val first: Int,
    val last: Int,
) {
    /** Only a family's first row has its name above the faces. */
    val hasTitle get() = first == 0
    val width get() = (last - first) * SheetSize.CELL_WIDTH
    val height get() = SheetSize.CELL_HEIGHT + if (hasTitle) SheetSize.TITLE_HEIGHT else 0f
}

/**
 * Places families, given by their [sizes] (number of people), in reading order. Small families share a line
 * when they fit; a family with more people than fit across continues on the next lines. Empty ones are left out.
 */
fun layoutSheet(sizes: List<Int>): List<SheetRow> {
    val rows = mutableListOf<SheetRow>()
    val bottom = SheetSize.PAGE_HEIGHT - SheetSize.MARGIN
    val lineHeight = SheetSize.TITLE_HEIGHT + SheetSize.CELL_HEIGHT
    var page = 0
    var y = SheetSize.MARGIN + SheetSize.HEADER_HEIGHT
    var usedColumns = 0 // of the line at y

    sizes.forEachIndexed { family, size ->
        if (size <= 0) return@forEachIndexed
        if (usedColumns == 0 || usedColumns + size > SheetSize.COLUMNS) {
            if (usedColumns > 0) y += lineHeight + SheetSize.GAP
            usedColumns = 0
            if (y + lineHeight > bottom) {
                page++
                y = SheetSize.MARGIN
            }
        }
        var first = 0
        while (first < size) {
            val last = minOf(size, first + SheetSize.COLUMNS)
            if (first > 0 && y + SheetSize.CELL_HEIGHT > bottom) {
                page++
                y = SheetSize.MARGIN
            }
            val row = SheetRow(page, SheetSize.MARGIN + usedColumns * SheetSize.CELL_WIDTH, y, family, first, last)
            rows += row
            if (size > SheetSize.COLUMNS) {
                // Nothing goes beside a family of several lines.
                y += row.height + if (last == size) SheetSize.GAP else 0f
            } else {
                usedColumns += size
            }
            first = last
        }
    }
    return rows
}
