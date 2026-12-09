package app.passvault

import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.EOFException
import java.io.File
import java.util.concurrent.TimeUnit
import kotlin.random.Random

/**
 * Age.kt against the official Go library on the same files. The test kit (AgeTest) is a fixed set; this makes new files each time, most
 * of them malformed (scripts/age-compare), and the two must agree on which open and on every byte they open to.
 *
 * Needs `age-compare` in AGE_BIN_DIR (scripts/age-compare/build.sh makes it). Skipped without it, except in CI, which sets
 * AGE_INTEROP_REQUIRED. AGE_COMPARE_COUNT and AGE_COMPARE_SEED choose how many files and which malformations: pull requests check a few
 * thousand from a fixed seed, the weekly run many more from a new one. Files they disagree on are kept in build/age-compare.
 */
class AgeCompareTest {
    @get:Rule val folder = TemporaryFolder()
    private val tool = System.getenv("AGE_BIN_DIR")?.takeIf { it.isNotBlank() }?.let { File(it, "age-compare") }?.takeIf { it.canExecute() }
    private val count = System.getenv("AGE_COMPARE_COUNT")?.toIntOrNull() ?: 3000
    private val seed = System.getenv("AGE_COMPARE_SEED")?.toLongOrNull() ?: 1L

    @Before fun officialLibrary() {
        if (System.getenv("AGE_INTEROP_REQUIRED") == "1") assertNotNull("AGE_BIN_DIR must hold age-compare", tool)
        assumeTrue("age-compare is not built; CI runs this test.", tool != null)
    }

    private fun run(vararg args: String): String {
        val errors = folder.newFile()
        val process = ProcessBuilder(listOf(tool!!.path) + args).redirectError(errors).start()
        val out = process.inputStream.readBytes()
        assertTrue("${args[0]} timed out", process.waitFor(10, TimeUnit.MINUTES))
        assertEquals("${args[0]}: ${errors.readText()}", 0, process.exitValue())
        return String(out).trim()
    }
    private fun DataInputStream.record() = ByteArray(readInt()).also(::readFully)
    /** The next record, or null at the end of the file. */
    private fun DataInputStream.recordOrNull(): ByteArray? { val size = try { readInt() } catch (_: EOFException) { return null }; return ByteArray(size).also(::readFully) }
    private fun DataOutputStream.record(bytes: ByteArray) { writeInt(bytes.size); write(bytes) }

    @Test fun bothOpenAndRefuseTheSameFiles() {
        run("generate", folder.root.path, "$seed", "$count")
        val kept = File("build/age-compare").apply { deleteRecursively() }
        val disagreements = ArrayList<String>(); var opened = 0; var refused = 0
        DataInputStream(File(folder.root, "files.bin").inputStream().buffered()).use { files ->
            val keys = List(2) { String(files.record()) }; val identities = keys.map(Age::parseIdentity)
            while (true) {
                val kind = String(files.recordOrNull() ?: break); val file = files.record(); val official = String(files.record()); val plain = files.record()
                val out = ByteArrayOutputStream()
                // Anything but an AgeException is a crash on a malformed file, and fails the comparison either way.
                val mine = try { Age.decrypt(ByteArrayInputStream(file), out, identities); "opened" } catch (e: AgeException) { "refused: ${e.kind}: ${e.message}" } catch (e: Exception) { "crashed: $e" }
                if (official == "opened") opened++ else refused++
                val agree = if (official == "opened") mine == "opened" && out.toByteArray().contentEquals(plain) else mine.startsWith("refused")
                // The screen checks the header alone before asking where to save: it must not refuse a file that opens.
                val header = if (mine != "opened") true else runCatching { Age.checkHeader(ByteArrayInputStream(file), identities) }.isSuccess
                if (agree && header) continue
                kept.mkdirs(); File(kept, "${disagreements.size}.age").writeBytes(file); File(kept, "keys.txt").writeText(keys.joinToString("\n", postfix = "\n"))
                disagreements += "${disagreements.size}.age ($kind): age $official; PassVault $mine${if (header) "" else ", but refuses its header"}"
            }
        }
        assertTrue("seed $seed, files kept in ${kept.absolutePath}:\n${disagreements.take(20).joinToString("\n")}", disagreements.isEmpty())
        // The comparison means little if nearly everything fails, or nearly everything opens, for the same reason.
        assertTrue("$opened opened, $refused refused", opened > count / 20 && refused > count / 3)
    }

    @Test fun keysAndFilesMadeByEitherWorkInTheOther() {
        run("generate", folder.root.path, "$seed", "$count")
        val random = Random(seed); var checked = 0
        DataOutputStream(File(folder.root, "passvault.bin").outputStream().buffered()).use { mine ->
            DataInputStream(File(folder.root, "keys.bin").inputStream().buffered()).use { keys ->
                while (true) {
                    val secret = String(keys.recordOrNull() ?: break); val recipient = String(keys.record()); val plain = keys.record(); val file = keys.record()
                    val identity = Age.parseIdentity(secret)
                    assertEquals(secret, identity.encoded); assertEquals(recipient, identity.recipient.encoded)
                    assertArrayEquals(secret.take(20), plain, ByteArrayOutputStream().also { Age.decrypt(ByteArrayInputStream(file), it, listOf(identity)) }.toByteArray())
                    // And back: to the official key, then to one PassVault made.
                    for (to in listOf(identity, Age.generateIdentity())) {
                        val text = random.nextBytes(random.nextInt(300))
                        mine.record(to.encoded.toByteArray()); mine.record(text)
                        mine.record(ByteArrayOutputStream().also { Age.encrypt(ByteArrayInputStream(text), it, listOf(to.recipient)) }.toByteArray())
                        checked++
                    }
                }
            }
        }
        assertTrue(checked >= 120)
        assertEquals("$checked", run("verify", folder.root.path))
    }
}
