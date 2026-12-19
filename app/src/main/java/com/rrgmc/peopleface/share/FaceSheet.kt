package com.rrgmc.peopleface.share

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import com.rrgmc.peopleface.data.Repository
import com.rrgmc.peopleface.data.db.PersonRow
import com.rrgmc.peopleface.data.db.Role
import com.rrgmc.peopleface.data.sortedByName
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withContext
import java.io.IOException
import java.io.OutputStream

/** People shown together on the sheet. A blank [title] leaves only the faces, names and tag. */
private class SheetFamily(
    val title: String,
    val people: List<PersonRow>,
    val tagName: String? = null,
    val tagColor: Int? = null,
)

/** Writes group [groupId] as a PDF of faces and names, for people without the app. Notes are never in it. */
suspend fun writeFaceSheet(
    repository: Repository,
    groupId: Long,
    individualsTitle: String,
    out: OutputStream,
) = withContext(Dispatchers.IO) {
    val group = repository.observeGroup(groupId).first() ?: throw IOException("Group $groupId is gone")
    val members = repository.observePersonsInGroup(groupId).first().groupBy { it.person.familyId }
    // The same order as the group screen: people on their own first.
    val (single, others) = repository.observeFamilies(groupId).first()
        .partition { members[it.id].orEmpty().size == 1 }
    val families = buildList {
        add(SheetFamily(individualsTitle, single.flatMap { members.getValue(it.id) }.sortedByName { it.person.name }))
        others.forEach { family ->
            val people = members[family.id].orEmpty()
            val tagged = people.firstOrNull()
            add(SheetFamily(family.name, people, tagged?.tagName, tagged?.tagColor))
        }
    }

    val document = PdfDocument()
    try {
        val pages = layoutSheet(families.map { it.people.size }).groupBy { it.page }
        for (number in 0..(pages.keys.maxOrNull() ?: 0)) {
            val info = PdfDocument.PageInfo.Builder(SheetSize.PAGE_WIDTH, SheetSize.PAGE_HEIGHT, number + 1).create()
            val page = document.startPage(info)
            if (number == 0) drawHeader(page.canvas, group.name)
            pages[number].orEmpty().forEach { row ->
                drawRow(page.canvas, row, families[row.family], showPersonTags = row.family == 0)
            }
            document.finishPage(page)
        }
        document.writeTo(out)
    } finally {
        document.close()
    }
}

private const val AVATAR = 64f
private val BACKGROUND = Color.rgb(0xF3, 0xF1, 0xEC)
private val FIGURE_BACKGROUND = Color.rgb(0xDD, 0xD9, 0xCF)
private val FIGURE = Color.rgb(0x8A, 0x84, 0x78)
private val PLACEHOLDER_TEXT = Color.rgb(0x66, 0x66, 0x66)

private fun textPaint(size: Float, style: Int = Typeface.NORMAL, textColor: Int = Color.BLACK) =
    TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = size
        color = textColor
        typeface = Typeface.create(Typeface.SANS_SERIF, style)
    }

private fun fill(fillColor: Int) = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = fillColor }

private fun drawHeader(canvas: Canvas, name: String) {
    val paint = textPaint(22f, Typeface.BOLD)
    val text = ellipsize(name, paint, SheetSize.PAGE_WIDTH - 2 * SheetSize.MARGIN)
    canvas.drawText(text, SheetSize.MARGIN, SheetSize.MARGIN + 22f, paint)
}

private fun drawRow(canvas: Canvas, row: SheetRow, family: SheetFamily, showPersonTags: Boolean) {
    // A light box tells families on the same line apart.
    val box = RectF(row.x + 2, row.y, row.x + row.width - 2, row.y + row.height - 2)
    canvas.drawRoundRect(box, 6f, 6f, fill(BACKGROUND))
    if (row.hasTitle) drawTitle(canvas, row, family)
    val facesTop = row.y + row.height - SheetSize.CELL_HEIGHT
    family.people.subList(row.first, row.last).forEachIndexed { i, person ->
        drawPerson(canvas, person, row.x + i * SheetSize.CELL_WIDTH, facesTop, showPersonTags)
    }
}

private fun drawTitle(canvas: Canvas, row: SheetRow, family: SheetFamily) {
    val left = row.x + 8
    val available = row.width - 16
    val paint = textPaint(11f, Typeface.BOLD)
    val hasTag = family.tagName != null && family.tagColor != null
    val title = ellipsize(family.title, paint, if (hasTag) available * 0.6f else available)
    canvas.drawText(title, left, row.y + 14, paint)
    if (hasTag) {
        val titleWidth = if (title.isEmpty()) 0f else paint.measureText(title) + 6
        drawTag(canvas, family.tagName!!, family.tagColor!!, left + titleWidth, row.y + 4.5f, available - titleWidth)
    }
}

/** Draws the tag with its left edge at [x], at most [maxWidth] wide. */
private fun drawTag(canvas: Canvas, name: String, color: Int, x: Float, top: Float, maxWidth: Float) {
    // Black or white, whichever reads better, as in the app's TagChip.
    val paint = textPaint(8f, Typeface.BOLD, if (Color.luminance(color) > 0.5f) Color.BLACK else Color.WHITE)
    val text = ellipsize(name, paint, maxWidth - 8)
    canvas.drawRoundRect(RectF(x, top, x + paint.measureText(text) + 8, top + 12), 3f, 3f, fill(color))
    canvas.drawText(text, x + 4, top + 9, paint)
}

private fun drawPerson(canvas: Canvas, row: PersonRow, x: Float, top: Float, showTag: Boolean) {
    val centerX = x + SheetSize.CELL_WIDTH / 2
    val circle = RectF(centerX - AVATAR / 2, top + 2, centerX + AVATAR / 2, top + 2 + AVATAR)
    val bitmap = row.thumb?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }
    if (bitmap != null) drawFace(canvas, bitmap, circle) else drawFigure(canvas, circle, row.person.role)

    val tagName = row.tagName
    val tagColor = row.tagColor
    if (showTag && tagName != null && tagColor != null) {
        val maxWidth = SheetSize.CELL_WIDTH - 8
        val width = minOf(maxWidth, textPaint(8f, Typeface.BOLD).measureText(tagName) + 8)
        drawTag(canvas, tagName, tagColor, centerX - width / 2, circle.bottom - 9, maxWidth)
    }

    val paint = if (row.person.isPlaceholder) {
        textPaint(10f, Typeface.ITALIC, PLACEHOLDER_TEXT)
    } else {
        textPaint(10f)
    }
    val name = row.person.name
    val layout = StaticLayout.Builder
        .obtain(name, 0, name.length, paint, (SheetSize.CELL_WIDTH - 8).toInt())
        .setAlignment(Layout.Alignment.ALIGN_CENTER)
        .setMaxLines(2)
        .setEllipsize(TextUtils.TruncateAt.END)
        .build()
    canvas.save()
    canvas.translate(x + 4, circle.bottom + 4)
    layout.draw(canvas)
    canvas.restore()
}

/** The middle square of [bitmap], cut to the circle. */
private fun drawFace(canvas: Canvas, bitmap: Bitmap, circle: RectF) {
    val scale = circle.width() / minOf(bitmap.width, bitmap.height)
    val matrix = Matrix().apply {
        setScale(scale, scale)
        postTranslate(circle.centerX() - bitmap.width * scale / 2, circle.centerY() - bitmap.height * scale / 2)
    }
    val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
        shader = BitmapShader(bitmap, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP).apply { setLocalMatrix(matrix) }
    }
    canvas.drawOval(circle, paint)
}

/** Head and shoulders for people without a photo, smaller for children as in the app. */
private fun drawFigure(canvas: Canvas, circle: RectF, role: Role) {
    canvas.drawOval(circle, fill(FIGURE_BACKGROUND))
    val size = circle.width() * if (role == Role.CHILD) 0.42f else 0.6f
    val centerX = circle.centerX()
    val bottom = circle.centerY() + circle.height() * 0.24f
    canvas.drawCircle(centerX, bottom - size * 0.6f, size * 0.22f, fill(FIGURE))
    val shoulders = RectF(centerX - size * 0.42f, bottom - size * 0.32f, centerX + size * 0.42f, bottom)
    canvas.drawRoundRect(shoulders, size * 0.16f, size * 0.16f, fill(FIGURE))
}

private fun ellipsize(text: String, paint: TextPaint, width: Float) =
    TextUtils.ellipsize(text, paint, width.coerceAtLeast(0f), TextUtils.TruncateAt.END).toString()
