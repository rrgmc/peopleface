package com.rrgmc.peopleface.ui.about

import org.junit.Assert.assertEquals
import org.junit.Test

class LicensesTest {
    private val apache = "\n   Apache License\n"

    /** Builds the two files the Gradle plugin writes. */
    private fun parse(vararg licenses: Pair<String, String>): List<LibraryLicense> {
        var texts = ByteArray(0)
        val metadata = StringBuilder()
        for ((name, text) in licenses) {
            val bytes = text.encodeToByteArray()
            metadata.append("${texts.size}:${bytes.size} $name\n")
            texts = texts + bytes + '\n'.code.toByte()
        }
        return parseLicenses(metadata.toString(), texts, apache)
    }

    @Test
    fun readsEachTextByItsBytes() {
        // "é" and "©" take two bytes each, so counting characters would cut the second text in the wrong place.
        val licenses = parse("Zlib" to "© José", "a library" to "MIT License")
        assertEquals(
            listOf(LibraryLicense("a library", "MIT License"), LibraryLicense("Zlib", "© José")),
            licenses,
        )
    }

    @Test
    fun addressOfTheApacheLicenseBecomesItsText() {
        val licenses = parse(
            "A" to "http://www.apache.org/licenses/LICENSE-2.0.txt",
            "B" to "https://www.apache.org/licenses/LICENSE-2.0",
            "C" to "https://developers.google.com/ml-kit/terms",
        )
        assertEquals(
            listOf("   Apache License", "   Apache License", "https://developers.google.com/ml-kit/terms"),
            licenses.map { it.text },
        )
    }

    @Test
    fun repeatedLibraryIsListedOnce() {
        assertEquals(1, parse("A" to "MIT License", "A" to "MIT License").size)
    }
}
