package com.rrgmc.peopleface.share

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SheetLayoutTest {
    @Test
    fun smallFamiliesShareALineUntilItIsFull() {
        val rows = layoutSheet(listOf(2, 0, 3, 4))
        assertEquals(listOf(0, 2, 3), rows.map { it.family }) // the empty one is left out
        assertEquals(rows[0].y, rows[1].y)
        assertEquals(rows[0].x + rows[0].width, rows[1].x, 0.01f)
        assertEquals(SheetSize.MARGIN, rows[2].x)
        assertTrue(rows[2].y >= rows[0].y + rows[0].height)
    }

    @Test
    fun bigFamilyContinuesOnTheNextLinesWithOneTitle() {
        val rows = layoutSheet(listOf(14, 1))
        assertEquals(listOf(0 to 6, 6 to 12, 12 to 14, 0 to 1), rows.map { it.first to it.last })
        assertEquals(listOf(true, false, false, true), rows.map { it.hasTitle })
        assertTrue(rows[3].y > rows[2].y)
    }

    @Test
    fun everybodyIsPlacedOnceInsideThePagesWithoutOverlap() {
        val sizes = listOf(40, 3, 1, 6, 7, 2, 2, 5, 13, 4, 4, 1, 1, 1, 100, 2)
        val rows = layoutSheet(sizes)
        sizes.forEachIndexed { family, size ->
            assertEquals((0 until size).toList(), rows.filter { it.family == family }.flatMap { it.first until it.last })
        }
        rows.forEach {
            assertTrue(it.x >= SheetSize.MARGIN && it.x + it.width <= SheetSize.PAGE_WIDTH - SheetSize.MARGIN + 0.01f)
            assertTrue(it.y >= SheetSize.MARGIN && it.y + it.height <= SheetSize.PAGE_HEIGHT - SheetSize.MARGIN + 0.01f)
        }
        for (a in rows) for (b in rows) {
            if (a === b || a.page != b.page) continue
            val apart = a.x + a.width <= b.x + 0.01f || b.x + b.width <= a.x + 0.01f ||
                a.y + a.height <= b.y + 0.01f || b.y + b.height <= a.y + 0.01f
            assertTrue("$a overlaps $b", apart)
        }
        assertEquals((0..rows.last().page).toList(), rows.map { it.page }.distinct())
    }

    @Test
    fun nobodyGivesNothing() = assertEquals(emptyList<SheetRow>(), layoutSheet(listOf(0)))
}
