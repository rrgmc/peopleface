package com.rrgmc.peopleface.data

import android.content.Context
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.room.withTransaction
import com.rrgmc.peopleface.data.db.AppDatabase
import com.rrgmc.peopleface.data.db.FamilyEntity
import com.rrgmc.peopleface.data.db.GroupEntity
import com.rrgmc.peopleface.data.db.PersonEntity
import com.rrgmc.peopleface.data.db.PhotoEntity
import com.rrgmc.peopleface.data.db.TagEntity
import com.rrgmc.peopleface.image.ImageUtils
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException
import java.io.OutputStream

/** Sends one group to other people, and adds a group received from someone as a new one. */
class GroupSharing(
    private val context: Context,
    private val db: AppDatabase,
    private val repository: Repository,
    private val isPicture: (ByteArray) -> Boolean = ::isSmallPicture,
) {
    /** Writes group [groupId] as a group file (see [GroupFileWriter]). Notes may be private: [includeNotes]. */
    suspend fun writeGroup(groupId: Long, includeNotes: Boolean, out: OutputStream) = withContext(Dispatchers.IO) {
        val group = repository.observeGroup(groupId).first() ?: throw IOException("Group $groupId is gone")
        val tags = repository.observeTags(groupId).first()
        val members = repository.observePersonsInGroup(groupId).first().map { it.person }.groupBy { it.familyId }
        fun notes(text: String) = if (includeNotes) text else ""
        GroupFileWriter(out).use { writer ->
            val families = repository.observeFamilies(groupId).first().map { family ->
                SharedFamily(
                    name = family.name,
                    notes = notes(family.notes),
                    tag = tags.indexOfFirst { it.id == family.tagId }.takeIf { it >= 0 },
                    people = members[family.id].orEmpty().map { person ->
                        val numbers = buildMap {
                            for (photo in repository.observePhotoThumbs(person.id).first()) {
                                val image = repository.photoImage(photo.id) ?: continue
                                put(photo.id, writer.addPhoto(image, photo.thumb))
                            }
                        }
                        SharedPerson(
                            name = person.name,
                            role = person.role,
                            notes = notes(person.notes),
                            placeholder = person.isPlaceholder,
                            photos = numbers.values.toList(),
                            thumbnail = numbers[person.thumbnailPhotoId],
                        )
                    },
                )
            }
            group.icon?.let { writer.addIcon(it) }
            writer.finish(
                SharedGroup(
                    name = group.name,
                    notes = notes(group.notes),
                    hasIcon = group.icon != null,
                    tags = tags.map { SharedTag(it.name, it.color) },
                    families = families,
                )
            )
        }
    }

    /** Adds the group in [file] as a new group, all or nothing, and returns its id. */
    suspend fun addGroup(file: File): Long = withContext(Dispatchers.IO) {
        GroupFileReader(file).use { reader ->
            val shared = reader.group
            db.withTransaction {
                val groupId = db.groupDao().insert(
                    GroupEntity(name = shared.name, notes = shared.notes, icon = reader.icon()?.let(::checked))
                )
                val tagIds = shared.tags.map {
                    db.tagDao().insert(TagEntity(groupId = groupId, name = it.name, color = it.color))
                }
                shared.families.forEachIndexed { i, family ->
                    val familyId = db.familyDao().insert(
                        FamilyEntity(
                            groupId = groupId,
                            name = family.name,
                            notes = family.notes,
                            tagId = family.tag?.let { tagIds[it] },
                            sortOrder = i + 1,
                        )
                    )
                    family.people.forEachIndexed { j, person -> addPerson(reader, familyId, j + 1, person) }
                }
                groupId
            }
        }
    }

    private suspend fun addPerson(reader: GroupFileReader, familyId: Long, sortOrder: Int, person: SharedPerson) {
        val personId = db.personDao().insert(
            PersonEntity(
                familyId = familyId,
                name = person.name,
                role = person.role,
                notes = person.notes,
                isPlaceholder = person.placeholder,
                sortOrder = sortOrder,
            )
        )
        for (number in person.photos) {
            val photoId = db.photoDao().insert(
                PhotoEntity(
                    personId = personId,
                    image = checked(reader.image(number)),
                    thumb = checked(reader.thumb(number)),
                )
            )
            if (number == person.thumbnail) db.personDao().setThumbnail(personId, photoId)
        }
    }

    private fun checked(picture: ByteArray) =
        picture.also { if (!isPicture(it)) throw InvalidGroupFileException() }

    /** A new empty file to share, readable by other apps through the FileProvider. Also removes old ones. */
    fun newShareFile(groupName: String, extension: String): File {
        val root = File(context.cacheDir, "share")
        val now = System.currentTimeMillis()
        // The receiving app may still be reading the last one, so it goes only after a while.
        root.listFiles()?.filter { now - it.lastModified() > KEEP_SHARED_MILLIS }?.forEach { it.deleteRecursively() }
        val dir = File(root, now.toString()).apply { mkdirs() }
        return File(dir, shareFileName(groupName, extension))
    }

    /** Copies [uri] here while its read permission lasts. Returns the name for [receivedFile]. */
    suspend fun receive(uri: Uri): String = withContext(Dispatchers.IO) {
        receivedDir.listFiles()?.forEach { it.delete() }
        val file = receivedFile("received_${System.currentTimeMillis()}")
        try {
            context.contentResolver.openInputStream(uri)?.use { input ->
                file.outputStream().use { out ->
                    val buffer = ByteArray(64 * 1024)
                    var total = 0L
                    while (true) {
                        val n = input.read(buffer)
                        if (n < 0) break
                        total += n
                        if (total > MAX_RECEIVED_BYTES) throw InvalidGroupFileException()
                        out.write(buffer, 0, n)
                    }
                }
            } ?: throw IOException("Cannot open $uri")
        } catch (e: Exception) {
            file.delete()
            throw e
        }
        file.name
    }

    fun receivedFile(name: String) = File(receivedDir, name)

    private val receivedDir get() = File(context.cacheDir, "received").apply { mkdirs() }

    companion object {
        const val GROUP_EXTENSION = "peopleface"

        /** Android knows no type for our extension; apps such as WhatsApp hand it over as plain bytes. */
        const val GROUP_MIME_TYPE = "application/octet-stream"

        private const val KEEP_SHARED_MILLIS = 60 * 60 * 1000L
        private const val MAX_RECEIVED_BYTES = 500L * 1024 * 1024
    }
}

/** A file name from a group name: "Class 3/B" -> "Class 3_B.peopleface". */
internal fun shareFileName(groupName: String, extension: String): String {
    val base = groupName.replace(Regex("""[\\/:*?"<>|\p{Cntrl}]"""), "_").trim().trim('.').take(60).trim()
    return "${base.ifEmpty { "group" }}.$extension"
}

/** Lists decode pictures whole, so a received one may not be larger than the app's own. */
private fun isSmallPicture(bytes: ByteArray): Boolean {
    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
    return bounds.outWidth in 1..ImageUtils.IMAGE_SIDE && bounds.outHeight in 1..ImageUtils.IMAGE_SIDE
}
