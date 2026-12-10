package app.passvault

import android.net.Uri
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import java.io.File

class FileRecoveryInstrumentedTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val output = File(context.cacheDir, "private-recovery-test-name.txt")
    private val source = FileVault(false, 42)
    private val journal = File(context.noBackupFilesDir, "passvault/file-recovery")
    @Before fun prepare() { FileRecovery(context).pending().forEach { FileRecovery(context).finish(it.id) }; output.writeBytes(byteArrayOf()) }
    @After fun clean() { FileRecovery(context).pending().forEach { FileRecovery(context).finish(it.id) }; output.delete() }

    @Test fun interruptedPlaintextIsRecoveredByANewInstance() {
        val first = FileRecovery(context)
        val id = first.begin(Uri.fromFile(output), source, true)
        output.writeText("synthetic partial plaintext")
        val disk = journal.readBytes().toString(Charsets.ISO_8859_1)
        assertFalse(disk.contains(output.name)); assertFalse(disk.contains("synthetic partial plaintext"))
        val restarted = FileRecovery(context)
        assertEquals(id, restarted.pending().single().id)
        assertEquals(source, restarted.pending().single().source)
        assertTrue(restarted.recover().isEmpty())
        assertTrue(!output.exists() || output.length() == 0L)
    }
    @Test fun completedOutputIsKeptAndFailedCleanupStaysDurableUntilAcknowledged() {
        val first = FileRecovery(context)
        val id = first.begin(Uri.fromFile(output), source, true)
        output.writeText("synthetic plaintext")
        val failed = FileRecovery(context).recover { false }.single()
        assertEquals(id, failed.id); assertTrue(failed.plaintext)
        assertEquals(id, FileRecovery(context).pending().single().id)
        FileRecovery(context).finish(id)
        assertTrue(FileRecovery(context).recover().isEmpty())
        assertEquals("synthetic plaintext", output.readText())
    }
    @Test fun aKnownChangedDestinationIsLeftForTheUser() {
        val first = FileRecovery(context)
        val id = first.begin(Uri.fromFile(output), source, true)
        output.writeText("concurrent provider data")
        first.stopAutomaticCleanup(id)

        val restarted = FileRecovery(context)
        assertEquals(id, restarted.recover { fail("must not delete a changed destination"); false }.single().id)
        assertEquals("concurrent provider data", output.readText())
    }

    @Test fun aChangedDestinationIsKeptEvenWhenTheJournalCouldNotRecordItAtOnce() {
        val recovery = FileRecovery(context)
        val id = recovery.begin(Uri.fromFile(output), source, true)
        output.writeText("concurrent provider data")
        val original = journal.readBytes()
        try {
            journal.writeBytes(original.copyOf().also { it[it.lastIndex] = (it.last().toInt() xor 1).toByte() })
            assertThrows(Exception::class.java) { recovery.stopAutomaticCleanup(id) }
        } finally { journal.writeBytes(original) }
        assertTrue(recovery.pending().single().automatic)
        // The next check, on resume or in another activity, records it before it removes anything.
        assertEquals(id, FileRecovery(context).recover { fail("must not delete a changed destination"); false }.single().id)
        assertFalse(FileRecovery(context).pending().single().automatic)
        assertEquals("concurrent provider data", output.readText())
    }

    @Test fun aChangedDestinationIsKeptWhenTheAppEndsBeforeTheJournalRecordsIt() {
        val marks = File(context.noBackupFilesDir, "passvault-kept-outputs")
        val recovery = FileRecovery(context)
        val id = recovery.begin(Uri.fromFile(output), source, true)
        output.writeText("concurrent provider data")
        val original = journal.readBytes()
        try {
            journal.writeBytes(original.copyOf().also { it[it.lastIndex] = (it.last().toInt() xor 1).toByte() })
            assertThrows(Exception::class.java) { recovery.stopAutomaticCleanup(id) }
        } finally { journal.writeBytes(original) }
        // A new process has only what is on disk.
        FileRecovery.kept.clear()
        assertEquals(listOf(id), marks.list()!!.toList())
        assertEquals(id, FileRecovery(context).recover { fail("must not delete a changed destination"); false }.single().id)
        assertFalse(FileRecovery(context).pending().single().automatic)
        assertEquals("the journal has taken over", 0, marks.list()!!.size)
        assertEquals("concurrent provider data", output.readText())
        // Acknowledging it removes a mark too.
        FileRecovery(context).stopAutomaticCleanup(id); assertEquals(1, marks.list()!!.size)
        FileRecovery(context).finish(id); assertEquals(0, marks.list()!!.size)
    }

    @Test fun malformedJournalRefusesNewOutputInsteadOfForgettingPendingCleanup() {
        val recovery = FileRecovery(context)
        recovery.begin(Uri.fromFile(output), source, true)
        val original = journal.readBytes()
        try {
            journal.writeBytes(original.copyOf().also { it[it.lastIndex] = (it.last().toInt() xor 1).toByte() })
            assertThrows(Exception::class.java) { FileRecovery(context).begin(Uri.fromFile(File(context.cacheDir, "another-output")), source, false) }
        } finally { journal.writeBytes(original) }
    }
}
