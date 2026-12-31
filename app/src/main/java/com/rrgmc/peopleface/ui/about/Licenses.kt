package com.rrgmc.peopleface.ui.about

import android.content.Context
import com.rrgmc.peopleface.R

/** A library in the app, and the text of its license. */
data class LibraryLicense(val name: String, val text: String)

/**
 * The licenses of the libraries in the app. The oss-licenses Gradle plugin collects them for every release build, so
 * the list follows the dependencies. A debug build only has a placeholder.
 */
fun loadLicenses(context: Context): List<LibraryLicense> {
    fun raw(id: Int) = context.resources.openRawResource(id).use { it.readBytes() }
    return parseLicenses(
        metadata = raw(R.raw.third_party_license_metadata).decodeToString(),
        texts = raw(R.raw.third_party_licenses),
        apacheLicense = raw(R.raw.apache_license_2_0).decodeToString(),
    )
}

/**
 * Each line of [metadata] is `<offset>:<length> <name>`, a range of bytes in [texts]. Many libraries only give the
 * address of the Apache License; those get [apacheLicense] itself, so it can be read without a browser.
 */
internal fun parseLicenses(metadata: String, texts: ByteArray, apacheLicense: String): List<LibraryLicense> =
    metadata.lines().filter { it.isNotBlank() }.map { line ->
        val (offset, length) = line.substringBefore(' ').split(':').map { it.toInt() }
        val text = texts.decodeToString(offset, offset + length).trim()
        LibraryLicense(
            name = line.substringAfter(' ').trim(),
            text = if (APACHE_ADDRESS.matches(text)) apacheLicense.trim('\n') else text,
        )
    }.distinct().sortedBy { it.name.lowercase() }

private val APACHE_ADDRESS = Regex("""https?://(www\.)?apache\.org/licenses/LICENSE-2\.0(\.txt|\.html)?""")
