package app.passvault

import org.junit.Assert.*
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.IOException

/**
 * These tests run on a computer, which has no Android build of the age library: the same as a phone where it does not load. File
 * encryption must then fail like any other file job, and everything else must go on working.
 */
class AgeWithoutLibraryTest {
    @Test fun fileEncryptionFailsWithoutCrashing() {
        val key = TestAgeKeys.postQuantum()
        // Twice: the first failure is an UnsatisfiedLinkError, later ones a NoClassDefFoundError. Both are Errors, which nothing catches.
        repeat(2) {
            val out = ByteArrayOutputStream()
            val failures = listOf<() -> Unit>({ Age.generateIdentity() }, { Age.recipient(key) }, { Age.encrypt(ByteArrayInputStream(ByteArray(5)), out, "age1pq1") },
                { Age.decrypt(ByteArrayInputStream(ByteArray(5)), out, listOf(key)) }, { Age.checkHeader(ByteArrayInputStream(ByteArray(5)), listOf(key)) })
            for (call in failures) assertThrows(IOException::class.java) { call() }
            assertEquals(0, out.size())
        }
    }

    @Test fun aVaultWithFileKeysStillOpens() {
        val records = listOf(FileKeys.record("key", TestAgeKeys.postQuantum(), ""), VaultRecord(name = "Login"))
        val opened = FileKeys.stamp(Records.decode(Records.encode(records)))
        assertEquals(records.first().ageIdentity, FileKeys.forEncryption(opened)!!.ageIdentity)
    }
}
