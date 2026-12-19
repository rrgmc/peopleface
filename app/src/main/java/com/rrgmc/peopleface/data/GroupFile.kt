package com.rrgmc.peopleface.data

import com.rrgmc.peopleface.data.db.Role
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.util.zip.Deflater
import java.util.zip.ZipEntry
import java.util.zip.ZipFile
import java.util.zip.ZipOutputStream

/** One group as it travels between phones. [SharedPerson.photos] are numbers of pictures in the group file. */
data class SharedGroup(
    val name: String,
    val notes: String = "",
    val hasIcon: Boolean = false,
    val tags: List<SharedTag> = emptyList(),
    val families: List<SharedFamily> = emptyList(),
) {
    val people: List<SharedPerson> get() = families.flatMap { it.people }
}

data class SharedTag(val name: String, val color: Int)

data class SharedFamily(
    val name: String,
    val notes: String = "",
    /** Position in [SharedGroup.tags]. */
    val tag: Int? = null,
    val people: List<SharedPerson> = emptyList(),
)

data class SharedPerson(
    val name: String,
    val role: Role,
    val notes: String = "",
    val placeholder: Boolean = false,
    val photos: List<Int> = emptyList(),
    /** The one of [photos] used as the person's picture. */
    val thumbnail: Int? = null,
)

/** The file is not a shared group, or is damaged. */
open class InvalidGroupFileException(cause: Throwable? = null) : IOException("Not a PeopleFace group", cause)

/** The file was made by a later version of the app, with a format this one doesn't know. */
class NewerGroupFileException : InvalidGroupFileException()

/**
 * Writes a group file: a zip with the pictures (photos/N.jpg, thumbs/N.jpg, icon.jpg) and group.json, which
 * describes the group. The pictures go first, one at a time, so a large group is never all in memory.
 */
class GroupFileWriter(out: OutputStream) : Closeable {
    private val zip = ZipOutputStream(out).apply { setLevel(Deflater.BEST_SPEED) } // JPEGs barely shrink
    private var photoCount = 0

    /** Returns the number of the photo, for [SharedPerson.photos]. */
    fun addPhoto(image: ByteArray, thumb: ByteArray): Int {
        val number = photoCount++
        add(photoEntry(number), image)
        add(thumbEntry(number), thumb)
        return number
    }

    fun addIcon(icon: ByteArray) = add(ICON_ENTRY, icon)

    /** Call once, after the pictures. */
    fun finish(group: SharedGroup) = add(GROUP_ENTRY, group.toJson().toString().toByteArray())

    private fun add(name: String, bytes: ByteArray) {
        zip.putNextEntry(ZipEntry(name))
        zip.write(bytes)
        zip.closeEntry()
    }

    override fun close() = zip.close()
}

/**
 * Reads a group file. It comes from someone else, so everything in it is checked and limited in size before
 * use; any problem throws [InvalidGroupFileException]. Entries are only read by the names expected here.
 */
class GroupFileReader(file: File) : Closeable {
    private val zip = try {
        ZipFile(file)
    } catch (e: IOException) {
        throw InvalidGroupFileException(e)
    }

    val group: SharedGroup = try {
        parseGroup(JSONObject(String(read(GROUP_ENTRY, MAX_JSON_BYTES))))
    } catch (e: Exception) {
        zip.close()
        throw e as? InvalidGroupFileException ?: InvalidGroupFileException(e)
    }

    fun image(photo: Int) = read(photoEntry(photo), MAX_IMAGE_BYTES)
    fun thumb(photo: Int) = read(thumbEntry(photo), MAX_THUMB_BYTES)
    fun icon(): ByteArray? = if (group.hasIcon) read(ICON_ENTRY, MAX_THUMB_BYTES) else null

    private fun read(name: String, maxBytes: Int): ByteArray = try {
        val entry = zip.getEntry(name) ?: throw InvalidGroupFileException()
        zip.getInputStream(entry).use { it.readAtMost(maxBytes) }
    } catch (e: IOException) {
        throw e as? InvalidGroupFileException ?: InvalidGroupFileException(e)
    }

    override fun close() = zip.close()
}

private const val FORMAT = "peopleface-group"

/** Raise only when an older app would misread the file; it then asks the user to update. */
private const val FORMAT_VERSION = 1

private const val GROUP_ENTRY = "group.json"
private const val ICON_ENTRY = "icon.jpg"
private fun photoEntry(number: Int) = "photos/$number.jpg"
private fun thumbEntry(number: Int) = "thumbs/$number.jpg"

// Android reads a database row through a 2 MB window, so nothing bigger may get in. The app's own pictures
// are far smaller (512 px and 192 px JPEGs).
private const val MAX_IMAGE_BYTES = 1024 * 1024
private const val MAX_THUMB_BYTES = 256 * 1024
private const val MAX_JSON_BYTES = 16 * 1024 * 1024
private const val MAX_TEXT_CHARS = 100_000
private const val MAX_PHOTOS = 10_000

private fun InputStream.readAtMost(maxBytes: Int): ByteArray {
    val out = ByteArrayOutputStream()
    val buffer = ByteArray(16 * 1024)
    while (true) {
        val n = read(buffer)
        if (n < 0) return out.toByteArray()
        if (out.size() + n > maxBytes) throw InvalidGroupFileException()
        out.write(buffer, 0, n)
    }
}

private fun SharedGroup.toJson() = JSONObject()
    .put("format", FORMAT)
    .put("version", FORMAT_VERSION)
    .put("name", name)
    .put("notes", notes)
    .put("icon", hasIcon)
    .put("tags", JSONArray(tags.map { JSONObject().put("name", it.name).put("color", it.color) }))
    .put("families", JSONArray(families.map { it.toJson() }))

private fun SharedFamily.toJson() = JSONObject()
    .put("name", name)
    .put("notes", notes)
    .putOpt("tag", tag)
    .put("people", JSONArray(people.map { it.toJson() }))

private fun SharedPerson.toJson() = JSONObject()
    .put("name", name)
    .put("role", role.name)
    .put("notes", notes)
    .put("placeholder", placeholder)
    .put("photos", JSONArray(photos))
    .putOpt("thumbnail", thumbnail)

private fun parseGroup(json: JSONObject): SharedGroup {
    if (json.optString("format") != FORMAT) throw InvalidGroupFileException()
    if (json.getInt("version") > FORMAT_VERSION) throw NewerGroupFileException()
    val tags = json.getJSONArray("tags").objects().map { SharedTag(it.text("name"), it.getInt("color")) }
    val group = SharedGroup(
        name = json.text("name"),
        notes = json.text("notes"),
        hasIcon = json.getBoolean("icon"),
        tags = tags,
        families = json.getJSONArray("families").objects().map { family ->
            SharedFamily(
                name = family.text("name"),
                notes = family.text("notes"),
                tag = family.optionalInt("tag")?.also { if (it !in tags.indices) throw InvalidGroupFileException() },
                people = family.getJSONArray("people").objects().map(::parsePerson),
            )
        },
    )
    if (group.name.isBlank() || group.people.sumOf { it.photos.size } > MAX_PHOTOS) throw InvalidGroupFileException()
    return group
}

private fun parsePerson(json: JSONObject): SharedPerson {
    val photos = json.getJSONArray("photos").let { list -> List(list.length()) { list.getInt(it) } }
    return SharedPerson(
        name = json.text("name"),
        role = Role.entries.find { it.name == json.getString("role") } ?: throw InvalidGroupFileException(),
        notes = json.text("notes"),
        placeholder = json.getBoolean("placeholder"),
        photos = photos,
        thumbnail = json.optionalInt("thumbnail")?.also { if (it !in photos) throw InvalidGroupFileException() },
    )
}

private fun JSONArray.objects() = List(length()) { getJSONObject(it) }

private fun JSONObject.optionalInt(key: String) = if (isNull(key)) null else getInt(key)

private fun JSONObject.text(key: String): String =
    getString(key).also { if (it.length > MAX_TEXT_CHARS) throw JSONException("$key is too long") }
