package app.passvault

import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertThrows
import org.junit.Test

/** Import failures are shown in the app's language: each has a catalog message, whose English is the exception's message. */
class ImportProblemTest {
    private fun strings(folder: String): Map<String, String> {
        val document = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(generatedStrings(folder, "strings_import.xml"))
        val nodes = document.getElementsByTagName("string")
        return (0 until nodes.length).map { nodes.item(it) }.associate {
            it.attributes.getNamedItem("name").nodeValue to it.textContent.replace("\\\"", "\"").replace("\\'", "'")
        }
    }
    private fun name(id: Int) = R.string::class.java.fields.first { it.getInt(null) == id }.name
    private fun problem(text: String) = assertThrows(ImportProblem::class.java) { Importers.importPlain(text.toByteArray()) }

    @Test fun everyImportErrorHasItsEnglishInTheCatalogAndIsTranslated() {
        val english = strings("values")
        val japanese = strings("values-ja")
        for (error in ImportError.entries) {
            val id = name(error.text)
            assertEquals(id, english[id]?.replace("%1\$d", "%d"), error.english)
            assertNotEquals(id, english[id], japanese[id])
        }
        assertEquals(ImportError.entries.size, english.size)
    }

    @Test fun recoveryInstructionsAreTypedSoTheAppCanTranslateThem() {
        val encrypted = problem("""{"encrypted": true, "items": []}""")
        assertEquals(ImportError.BITWARDEN_ENCRYPTED, encrypted.error)
        assertEquals(ImportError.BITWARDEN_ENCRYPTED.english, encrypted.message)
        assertEquals(ImportError.CSV, problem("colour,shape\nred,round\n").error)
        assertEquals(ImportError.CSV_DUPLICATE, problem("name,password,password\na,b,c\n").error)
        assertEquals(ImportError.XML, problem("<notKeePass/>").error)
    }

    @Test fun argumentsAreFormattedIntoTheEnglishMessage() {
        val version = ImportProblem(ImportError.PKB_VERSION, 7)
        assertEquals("Unsupported Password Keeper backup version 7.", version.message)
        assertEquals(listOf<Any>(7), version.args.toList())
    }
}
