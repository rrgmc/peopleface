package com.rrgmc.peopleface.data

import android.content.Context
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import com.rrgmc.peopleface.data.db.AppDatabase
import com.rrgmc.peopleface.data.db.Role
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import java.io.File
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

@RunWith(RobolectricTestRunner::class)
class GroupSharingTest {
    @get:Rule
    val folder = TemporaryFolder()

    private lateinit var db: AppDatabase
    private lateinit var repo: Repository
    private lateinit var sharing: GroupSharing

    /** Stands for bytes that aren't a usable picture. */
    private val badPicture = byteArrayOf(99)

    @Before
    fun setUp() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        db = Room.inMemoryDatabaseBuilder(context, AppDatabase::class.java).allowMainThreadQueries().build()
        repo = Repository(db)
        sharing = GroupSharing(context, db, repo, isPicture = { !it.contentEquals(badPicture) })
    }

    @After
    fun tearDown() = db.close()

    private suspend fun sampleGroup(): Long {
        val group = repo.addGroup("School", "Gate code")
        repo.setGroupIcon(group, byteArrayOf(7))
        repo.addTag(group, "Art", 0xFF43A047.toInt())
        val bus = repo.addTag(group, "Bus", 0xFF1E88E5.toInt())
        val silva = repo.addFamily(group, "Silva", "Moved here in May")
        val costa = repo.addFamily(group, "Costa")
        repo.reorderFamilies(listOf(costa, silva))
        repo.setFamilyTag(silva, bus)
        repo.addPerson(silva, "Dad", Role.ADULT, placeholder = true)
        val bia = repo.addPerson(silva, "Bia", Role.CHILD, notes = "Likes chess")
        repo.addPerson(silva, "Ana", Role.CHILD)
        repo.addPhoto(bia, byteArrayOf(1), byteArrayOf(11))
        repo.setThumbnail(bia, repo.addPhoto(bia, byteArrayOf(2), byteArrayOf(22)))
        return group
    }

    private suspend fun shared(group: Long, includeNotes: Boolean): File =
        folder.newFile().also { file -> file.outputStream().use { sharing.writeGroup(group, includeNotes, it) } }

    @Test
    fun sharedGroupIsAddedAsANewOneWithEverything(): Unit = runBlocking {
        val original = sampleGroup()
        val added = sharing.addGroup(shared(original, includeNotes = true))

        assertEquals(2, repo.observeGroups().first().size) // the original is still there
        val group = repo.observeGroup(added).first()!!
        assertEquals("School", group.name)
        assertEquals("Gate code", group.notes)
        assertEquals(listOf<Byte>(7), group.icon?.toList())
        assertEquals(listOf("Art", "Bus"), repo.observeTags(added).first().map { it.name })

        val families = repo.observeFamilies(added).first()
        assertEquals(listOf("Costa", "Silva"), families.map { it.name })
        assertEquals("Moved here in May", families[1].notes)
        val people = repo.observePersonsInFamily(families[1].id).first()
        assertEquals(listOf("Dad", "Bia", "Ana"), people.map { it.person.name })
        assertEquals(listOf(true, false, false), people.map { it.person.isPlaceholder })
        assertEquals("Bus", people[0].tagName)
        assertEquals(0xFF1E88E5.toInt(), people[0].tagColor)

        val bia = people[1]
        assertEquals("Likes chess", bia.person.notes)
        assertEquals(listOf<Byte>(22), bia.thumb?.toList())
        val photos = repo.observePhotoThumbs(bia.person.id).first()
        assertEquals(listOf<Byte>(1, 2), photos.map { repo.photoImage(it.id)!!.single() })
        assertNull(people[2].thumb)
    }

    @Test
    fun notesAreLeftOutUnlessAskedFor(): Unit = runBlocking {
        val file = shared(sampleGroup(), includeNotes = false)
        val group = GroupFileReader(file).use { it.group }
        assertEquals("", group.notes)
        assertTrue(group.families.all { it.notes.isEmpty() })
        assertTrue(group.people.all { it.notes.isEmpty() })
    }

    @Test
    fun badPictureAddsNothing(): Unit = runBlocking {
        val file = folder.newFile()
        GroupFileWriter(file.outputStream()).use { writer ->
            val good = writer.addPhoto(byteArrayOf(1), byteArrayOf(1))
            val bad = writer.addPhoto(badPicture, byteArrayOf(1))
            val person = SharedPerson("Ana", Role.CHILD, photos = listOf(good, bad))
            writer.finish(SharedGroup("School", families = listOf(SharedFamily("Silva", people = listOf(person)))))
        }
        assertThrows(InvalidGroupFileException::class.java) { runBlocking { sharing.addGroup(file) } }
        assertTrue(repo.observeGroups().first().isEmpty())
    }

    @Test
    fun otherFilesAreRefused() {
        assertInvalid(folder.newFile().apply { writeText("SQLite format 3") })
        assertInvalid(zipOf("readme.txt" to "hi"))
        assertInvalid(zipOf("group.json" to "not json"))
        assertInvalid(zipOf("group.json" to "{}"))
        val unknownTag = """{"format":"peopleface-group","version":1,"name":"A","notes":"","icon":false,"tags":[],
            "families":[{"name":"B","notes":"","tag":3,"people":[]}]}"""
        assertInvalid(zipOf("group.json" to unknownTag))
        assertThrows(NewerGroupFileException::class.java) {
            GroupFileReader(zipOf("group.json" to """{"format":"peopleface-group","version":2}"""))
        }
    }

    @Test
    fun hugeOrMissingPicturesAreRefused() {
        val file = folder.newFile()
        GroupFileWriter(file.outputStream()).use {
            it.addPhoto(ByteArray(3_000_000), byteArrayOf(1))
            it.finish(SharedGroup("School"))
        }
        GroupFileReader(file).use { reader ->
            assertThrows(InvalidGroupFileException::class.java) { reader.image(0) }
            assertThrows(InvalidGroupFileException::class.java) { reader.image(1) }
        }
    }

    @Test
    fun fileNamesAreSafe() {
        assertEquals("Class 3_B.pdf", shareFileName("Class 3/B", "pdf"))
        assertEquals("group.peopleface", shareFileName(" .. ", "peopleface"))
        assertEquals("Colégio Aurora.peopleface", shareFileName("Colégio Aurora", "peopleface"))
    }

    private fun assertInvalid(file: File) {
        assertThrows(InvalidGroupFileException::class.java) { GroupFileReader(file).close() }
    }

    private fun zipOf(vararg entries: Pair<String, String>): File = folder.newFile().also { file ->
        ZipOutputStream(file.outputStream()).use { zip ->
            entries.forEach { (name, text) ->
                zip.putNextEntry(ZipEntry(name))
                zip.write(text.toByteArray())
                zip.closeEntry()
            }
        }
    }
}
