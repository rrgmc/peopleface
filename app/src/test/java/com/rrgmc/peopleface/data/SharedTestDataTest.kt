package com.rrgmc.peopleface.data

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.net.Uri
import androidx.test.core.app.ApplicationProvider
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import java.io.File
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/**
 * Reads the files in testdata/, which the iOS app must read the same way (see testdata/README.md).
 * Tests run in the module dir.
 */
@RunWith(RobolectricTestRunner::class)
class SharedTestDataTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val context = ApplicationProvider.getApplicationContext<Context>()
    private val testData = File("../testdata")
    private val versions = File("schemas/com.rrgmc.peopleface.data.db.AppDatabase").list().orEmpty()
        .map { it.removeSuffix(".json").toInt() }.sorted()

    private lateinit var container: AppContainer

    @Before
    fun setUp() {
        container = AppContainer(context)
    }

    @After
    fun tearDown() = container.closeDatabase()

    @Test
    fun groupFileIsAdded(): Unit = runBlocking {
        val id = container.sharing.addGroup(File(testData, "sample.peopleface"))
        assertEquals(expectedGroups(versions.last()).first(), storedGroup(id))
    }

    /** ios/group.peopleface is written by the sharing code of the iOS app. */
    @Test
    fun groupFileFromIosIsAdded(): Unit = runBlocking {
        val id = container.sharing.addGroup(File(testData, "ios/group.peopleface"))
        assertEquals(expectedGroups(versions.last()).first(), storedGroup(id))
    }

    @Test
    fun everyDatabaseVersionHasASample() {
        val samples = File(testData, "db").list().orEmpty().filter { it.endsWith(".db") }
        assertEquals(versions.map { "v$it.db" }.toSet(), samples.toSet())
    }

    @Test
    fun backupsOfEveryVersionAreImported(): Unit = runBlocking {
        for (version in versions) {
            container.backup.import(Uri.fromFile(File(testData, "db/v$version.db").absoluteFile))
            container = AppContainer(context) // the app restarts after an import
            val groups = container.repository.observeGroups().first().map { storedGroup(it.group.id) }
            assertEquals("version $version", expectedGroups(version), groups)
            assertEquals(versions.last(), container.database.openHelper.readableDatabase.version)
        }
    }

    /** ios/backup.db is written by the export code of the iOS app. */
    @Test
    fun backupFromIosIsImported(): Unit = runBlocking {
        val backup = File(testData, "ios/backup.db")
        assertEquals(versions.last(), openCopy(backup).use { it.version })
        importAndCompare(backup)
    }

    /**
     * Room trusts the identity hash of a database of the newest version. Without that hash it compares the
     * tables themselves.
     */
    @Test
    fun backupFromIosHasTheTablesRoomExpects(): Unit = runBlocking {
        val withoutHash = folder.newFile()
        openCopy(File(testData, "ios/backup.db"), withoutHash).use { it.execSQL("DROP TABLE room_master_table") }
        importAndCompare(withoutHash)
    }

    /** Opens a copy, because opening a file could change it. */
    private fun openCopy(file: File, copy: File = folder.newFile()): SQLiteDatabase {
        file.copyTo(copy, overwrite = true)
        return SQLiteDatabase.openDatabase(copy.path, null, SQLiteDatabase.OPEN_READWRITE)
    }

    private suspend fun importAndCompare(backup: File) {
        container.backup.import(Uri.fromFile(backup.absoluteFile))
        container = AppContainer(context) // the app restarts after an import
        val groups = container.repository.observeGroups().first().map { storedGroup(it.group.id) }
        assertEquals(expectedGroups(versions.last()), groups)
    }

    /** The groups described by db/vN.json; their photo numbers are those of the files in pictures/. */
    private fun expectedGroups(version: Int): List<SharedGroup> {
        val groups = JSONObject(File(testData, "db/v$version.json").readText()).getJSONArray("groups")
        return List(groups.length()) { i ->
            val file = folder.newFile()
            ZipOutputStream(file.outputStream()).use { zip ->
                zip.putNextEntry(ZipEntry("group.json"))
                zip.write(groups.getJSONObject(i).toString().toByteArray())
                zip.closeEntry()
            }
            GroupFileReader(file).use { it.group }
        }
    }

    /** Group [id] of the database, with its photos numbered by the files in pictures/ that they equal. */
    private suspend fun storedGroup(id: Long): SharedGroup {
        val file = folder.newFile()
        file.outputStream().use { container.sharing.writeGroup(id, includeNotes = true, it) }
        return GroupFileReader(file).use { reader ->
            reader.icon()?.let { assertArrayEquals(picture("icon"), it) }
            fun fileNumber(photo: Int): Int {
                val number = (0 until PICTURES).single { picture("$it").contentEquals(reader.image(photo)) }
                assertArrayEquals(picture("$number-thumb"), reader.thumb(photo))
                return number
            }
            reader.group.copy(
                families = reader.group.families.map { family ->
                    family.copy(
                        people = family.people.map { person ->
                            person.copy(
                                photos = person.photos.map(::fileNumber),
                                thumbnail = person.thumbnail?.let(::fileNumber),
                            )
                        }
                    )
                }
            )
        }
    }

    private fun picture(name: String) = File(testData, "pictures/$name.jpg").readBytes()

    private companion object {
        const val PICTURES = 6
    }
}
