package app.passvault

import android.content.ContentProvider
import android.content.ContentResolver
import android.content.ContentValues
import android.content.pm.ProviderInfo
import android.database.Cursor
import android.net.Uri
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.provider.MediaStore
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.After
import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.io.FileNotFoundException
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/** File encryption through ContentResolver streams, with the official age library on Android. */
class FileCryptInstrumentedTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val directory = File(context.cacheDir, "filecrypt-test").apply { mkdirs() }
    @After fun clean() { directory.deleteRecursively() }

    @Test fun recognisesTheSameDocumentUnderDifferentUris() {
        val authority = "com.android.externalstorage.documents"
        val doc = android.provider.DocumentsContract.buildDocumentUri(authority, "primary:Download/report.pdf")
        // The same document reached through a tree grant has a different URI.
        val viaTree = android.provider.DocumentsContract.buildDocumentUriUsingTree(android.provider.DocumentsContract.buildTreeDocumentUri(authority, "primary:Download"), "primary:Download/report.pdf")
        assertTrue(FileCrypt.sameDocument(doc, doc)); assertTrue(FileCrypt.sameDocument(doc, viaTree))
        assertFalse(FileCrypt.sameDocument(doc, android.provider.DocumentsContract.buildDocumentUri(authority, "primary:Download/report.pdf.age")))
        assertFalse(FileCrypt.sameDocument(doc, android.provider.DocumentsContract.buildDocumentUri("other.provider", "primary:Download/report.pdf")))
        assertFalse(FileCrypt.sameDocument(Uri.fromFile(File("/a")), Uri.fromFile(File("/b"))))
    }

    @Test fun recognisesTheSameFileReachedThroughDifferentAuthorities() {
        val source = File(directory, "report.pdf").apply { writeBytes(byteArrayOf(1, 2, 3)) }
        val firstAuthority = "app.passvault.test.first"; val otherAuthority = "app.passvault.test.other"
        val from = DocumentsContract.buildDocumentUri(firstAuthority, "source")
        val to = DocumentsContract.buildDocumentUri(otherAuthority, "existing")
        // Two authorities and document ids open the same underlying file. No hard links (which Android's app policy can prohibit).
        val provider = WriteRefusingProvider(source, source, false, allowWrites = true)
        provider.attachInfo(context, ProviderInfo().apply { authority = "$firstAuthority;$otherAuthority" })
        val resolver = ContentResolver.wrap(provider)
        assertFalse(FileCrypt.sameDocument(from, to))
        assertThrows(FileCrypt.SameFile::class.java) {
            FileCrypt.encrypt(resolver, from, to, Age.generateIdentity(), { false }) {}
        }
        // Refused before it was opened for writing, which some providers take as replacing it.
        assertEquals(0, provider.writeAttempts)
        assertArrayEquals(byteArrayOf(1, 2, 3), source.readBytes())
        // An empty source is not mistaken for an unused save target.
        source.writeBytes(byteArrayOf())
        assertThrows(FileCrypt.SameFile::class.java) { FileCrypt.encrypt(resolver, from, to, Age.generateIdentity(), { false }) {} }
        assertTrue(source.exists()); assertEquals(0, provider.deletions)
    }

    @Test fun aFileWrittenAfterTheDestinationWasCheckedIsPreserved() {
        val target = File(directory, "growing.pvault").apply { createNewFile() }
        val original = byteArrayOf(4, 3, 2, 1)
        assertThrows(FileCrypt.UnsafeTarget::class.java) {
            // Another app writes after PassVault has opened and checked the destination.
            FileCrypt.writeWhole(context.contentResolver, Uri.fromFile(target), byteArrayOf(9, 8)) { target.writeBytes(original) }
        }
        assertArrayEquals(original, target.readBytes())
    }

    @Test fun cancellationWakesAProviderPipeWithNoData() {
        val key = Age.generateIdentity()
        for (checking in listOf(true, false)) {
            val pipe = ParcelFileDescriptor.createPipe()
            val opened = CountDownLatch(1)
            val target = File(directory, "cancelled-provider.bin")
            val provider = object : TestDocumentProvider() {
                override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
                    if (DocumentsContract.getDocumentId(uri) == "target") {
                        assertTrue(mode == "r" || mode == "rw")
                        return ParcelFileDescriptor.open(target, ParcelFileDescriptor.MODE_READ_WRITE or ParcelFileDescriptor.MODE_CREATE)
                    }
                    assertEquals("r", mode)
                    opened.countDown()
                    return pipe[0]
                }
            }
            val authority = "app.passvault.test.cancel-read"
            provider.attachInfo(context, ProviderInfo().apply { this.authority = authority })
            val resolver = ContentResolver.wrap(provider)
            val uri = DocumentsContract.buildDocumentUri(authority, "source")
            val targetUri = DocumentsContract.buildDocumentUri(authority, "target")
            val cancellation = FileCrypt.ReadCancellation()
            val worker = Executors.newSingleThreadExecutor()
            try {
                val result = worker.submit {
                    assertThrows(FileCrypt.Cancelled::class.java) {
                        if (checking) FileCrypt.check(resolver, uri, listOf(key), cancellation)
                        else FileCrypt.decrypt(resolver, uri, targetUri, listOf(key),
                            { cancellation.cancelled }, readCancellation = cancellation) {}
                    }
                }
                assertTrue(opened.await(5, TimeUnit.SECONDS))
                // Keep the writer open. Only closing the read stream can wake the pending read.
                assertThrows(java.util.concurrent.TimeoutException::class.java) { result.get(200, TimeUnit.MILLISECONDS) }
                cancellation.cancel()
                result.get(5, TimeUnit.SECONDS)
                assertTrue(!target.exists() || target.length() == 0L)
            } finally {
                pipe[1].close()
                worker.shutdownNow()
            }
        }
    }

    @Test fun writesToAndroidDownloadsUsingACheckedDescriptor() {
        val resolver = context.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, "passvault-test-${java.util.UUID.randomUUID()}.bin")
            put(MediaStore.Downloads.MIME_TYPE, "application/octet-stream")
        }
        val uri = checkNotNull(resolver.insert(MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY), values))
        try {
            val expected = byteArrayOf(1, 2, 3, 4)
            FileCrypt.writeWhole(resolver, uri, expected)
            assertArrayEquals(expected, resolver.openInputStream(uri)?.use { it.readBytes() })
            assertThrows(FileCrypt.UnsafeTarget::class.java) { FileCrypt.writeWhole(resolver, uri, byteArrayOf(5)) }
            assertArrayEquals(expected, resolver.openInputStream(uri)?.use { it.readBytes() })
        } finally {
            resolver.delete(uri, null, null)
        }
    }

    @Test fun failingToOpenAnExistingTargetDoesNotDeleteIt() {
        val source = File(directory, "source.bin").apply { writeBytes(byteArrayOf(4, 5, 6)) }
        val identity = Age.generateIdentity()
        // Providers can fail by throwing or by returning null. Neither encryption nor decryption owns the destination yet.
        for (nullOnWrite in listOf(false, true)) for (decrypting in listOf(false, true)) {
            val original = byteArrayOf(1, 2, 3)
            val target = File(directory, "existing.bin").apply { writeBytes(original) }
            val provider = WriteRefusingProvider(source, target, nullOnWrite)
            val authority = "app.passvault.test.documents"
            provider.attachInfo(context, ProviderInfo().apply { this.authority = authority })
            val resolver = ContentResolver.wrap(provider)
            val uri = DocumentsContract.buildDocumentUri(authority, "existing")
            val sourceUri = DocumentsContract.buildDocumentUri(authority, "source")
            val process = {
                if (decrypting) FileCrypt.decrypt(resolver, sourceUri, uri, listOf(identity), { false }) {}
                else FileCrypt.encrypt(resolver, sourceUri, uri, identity, { false }) {}
            }
            assertThrows(FileCrypt.UnsafeTarget::class.java) { process() }
            assertEquals(0, provider.writeAttempts)
            assertEquals(0, provider.deletions)
            assertArrayEquals(original, target.readBytes())
            // Deletion is supported even though opening for writing is refused: the old cleanup would have destroyed this file.
            assertTrue(FileCrypt.delete(resolver, uri))
            assertEquals(1, provider.deletions)
            assertFalse(target.exists())
            // An unused empty document is left there: deleting it after a separate check could race another writer.
            target.writeBytes(byteArrayOf())
            assertThrows(FileNotFoundException::class.java) { process() }
            assertEquals(2, provider.writeAttempts)
            assertEquals(1, provider.deletions)
            assertTrue(target.exists())
            assertEquals(0L, target.length())
        }
    }

    @Test fun savesToProvidersThatOnlyStream() {
        val identity = Age.generateIdentity()
        val content = ByteArray(5 * CHUNK + 7) { (it * 7).toByte() }
        val plain = File(directory, "stream-plain.bin").apply { writeBytes(content) }
        // Storage apps either refuse "rw", as Android tells them to, or look only for a "w" and return a pipe for it.
        for (refuseReadWrite in listOf(true, false)) {
            val provider = StreamProvider(refuseReadWrite); val resolver = provider.resolver(context)
            val backup = provider.add("backup.pvault")
            FileCrypt.writeWhole(resolver, backup, content)
            assertArrayEquals(content, provider.stored("backup.pvault"))
            val sealed = provider.add("plain.age"); val opened = provider.add("plain.bin")
            FileCrypt.encrypt(resolver, Uri.fromFile(plain), sealed, identity, { false }, readCancellation = FileCrypt.ReadCancellation()) {}
            provider.stored("plain.age")
            FileCrypt.decrypt(resolver, sealed, opened, listOf(identity), { false }, readCancellation = FileCrypt.ReadCancellation()) {}
            assertArrayEquals(content, provider.stored("plain.bin"))
        }
    }

    @Test fun aStreamingProvidersExistingFileIsNeverOpenedForWriting() {
        for (refuseReadWrite in listOf(true, false)) {
            val provider = StreamProvider(refuseReadWrite); val resolver = provider.resolver(context)
            val existing = provider.add("existing.pvault", byteArrayOf(1, 2, 3))
            assertThrows(FileCrypt.UnsafeTarget::class.java) { FileCrypt.writeWhole(resolver, existing, byteArrayOf(9)) }
            // Its content cannot be fetched now, so reading it gives nothing. The size it reports says it is not empty.
            val offline = provider.add("offline.pvault", byteArrayOf(1, 2, 3)); provider.offline += "offline.pvault"
            assertThrows(FileCrypt.UnsafeTarget::class.java) { FileCrypt.writeWhole(resolver, offline, byteArrayOf(9)) }
            assertEquals(0, provider.writeAttempts)
            assertArrayEquals(byteArrayOf(1, 2, 3), provider.files["existing.pvault"])
            assertArrayEquals(byteArrayOf(1, 2, 3), provider.files["offline.pvault"])
        }
    }

    @Test fun aFileThatOnlySeemsEmptyIsNeverDeleted() {
        // The provider is offline: an existing file streams nothing, and it reports no size either. It looks just like a new file.
        val provider = StreamProvider(true, reportsSize = false); val resolver = provider.resolver(context)
        val existing = provider.add("existing.bin", byteArrayOf(1, 2, 3)); provider.offline += "existing.bin"
        assertThrows(FileCrypt.Cancelled::class.java) {
            FileCrypt.encrypt(resolver, Uri.fromFile(File(directory, "unused.bin")), existing, Age.generateIdentity(), { true }) {}
        }
        provider.refuseWrites = true
        assertThrows(FileNotFoundException::class.java) { FileCrypt.writeWhole(resolver, existing, byteArrayOf(9)) }
        assertArrayEquals(byteArrayOf(1, 2, 3), provider.files["existing.bin"])
        // A new file there can still be written, and an automatic backup removes the one it made itself when that fails.
        provider.refuseWrites = false
        FileCrypt.writeWhole(resolver, provider.add("new.pvault"), byteArrayOf(4, 5))
        assertArrayEquals(byteArrayOf(4, 5), provider.stored("new.pvault"))
        provider.refuseWrites = true
        val folder = AutoBackupFiles.folder(resolver, DocumentsContract.buildTreeDocumentUri(StreamProvider.AUTHORITY, "folder"))
        assertThrows(FileNotFoundException::class.java) { AutoBackupFiles.writeToFolder(folder, byteArrayOf(4), java.time.Instant.parse("2026-12-11T10:00:00Z")) }
        assertEquals(1, provider.created); assertEquals(setOf("existing.bin", "new.pvault"), provider.files.keys.toSet())
    }

    @Test fun aFailedOrCancelledStreamLeavesNothing() {
        val identity = Age.generateIdentity()
        val plain = File(directory, "stream-source.bin").apply { writeBytes(ByteArray(8 * CHUNK) { it.toByte() }) }
        val sealed = File(directory, "stream-source.age")
        FileCrypt.encrypt(context.contentResolver, Uri.fromFile(plain), Uri.fromFile(sealed), identity, { false }) {}
        val damaged = File(directory, "stream-damaged.age").apply { writeBytes(sealed.readBytes().also { it[it.size - 5] = (it[it.size - 5].toInt() xor 1).toByte() }) }
        val provider = StreamProvider(true); val resolver = provider.resolver(context)
        assertThrows(AgeException::class.java) { FileCrypt.decrypt(resolver, Uri.fromFile(damaged), provider.add("damaged.bin"), listOf(identity), { false }) {} }
        assertFalse("damaged.bin" in provider.files)
        assertTrue("the provider is told the stream is not a whole file", provider.failed.await(5, TimeUnit.SECONDS))
        // One that stops reading blocks the write. Only closing the output can wake it.
        provider.stalled = true
        val target = provider.add("stalled.bin"); val cancellation = FileCrypt.ReadCancellation(); val worker = Executors.newSingleThreadExecutor()
        try {
            val result = worker.submit { assertThrows(FileCrypt.Cancelled::class.java) {
                FileCrypt.decrypt(resolver, Uri.fromFile(sealed), target, listOf(identity), { cancellation.cancelled }, readCancellation = cancellation) {}
            } }
            assertThrows(java.util.concurrent.TimeoutException::class.java) { result.get(500, TimeUnit.MILLISECONDS) }
            cancellation.cancel()
            result.get(5, TimeUnit.SECONDS)
        } finally { worker.shutdownNow() }
        assertFalse("stalled.bin" in provider.files)
    }

    @Test fun plaintextThatCannotBeEmptiedIsDeletedAtOnce() {
        val identity = Age.generateIdentity()
        val plain = File(directory, "proxy-plain.bin").apply { writeBytes(ByteArray(3 * CHUNK) { it.toByte() }) }
        val sealed = File(directory, "proxy.age")
        FileCrypt.encrypt(context.contentResolver, Uri.fromFile(plain), Uri.fromFile(sealed), identity, { false }) {}
        val damaged = File(directory, "proxy-damaged.age").apply { writeBytes(sealed.readBytes().also { it[it.size - 5] = (it[it.size - 5].toInt() xor 1).toByte() }) }
        // Android's proxy descriptors, which network storage apps use, are regular files that cannot be truncated.
        val provider = ProxyProvider(context, File(directory, "proxy-target.bin")); val resolver = provider.resolver(context)
        try {
            FileCrypt.decrypt(resolver, Uri.fromFile(sealed), provider.create(), listOf(identity), { false }) {}
            assertArrayEquals(plain.readBytes(), provider.file.readBytes())
            assertThrows(AgeException::class.java) { FileCrypt.decrypt(resolver, Uri.fromFile(damaged), provider.create(), listOf(identity), { false }) {} }
            assertTrue("plaintext reached the provider before the damage was found", provider.peak > 0)
            assertFalse(provider.file.exists())
            // If it cannot be deleted either, the user is told, and the next start may try again.
            provider.deletable = false
            val e = assertThrows(FileCrypt.LeftBehind::class.java) { FileCrypt.decrypt(resolver, Uri.fromFile(damaged), provider.create(), listOf(identity), { false }) {} }
            assertFalse(e.changedTarget); assertTrue(e.cause is AgeException)
        } finally { provider.close() }
    }

    @Test fun aFailedAutomaticBackupLeavesNoFileInTheFolder() {
        val now = java.time.Instant.parse("2026-12-10T10:00:00Z")
        val provider = StreamProvider(true); val resolver = provider.resolver(context)
        val folder = AutoBackupFiles.folder(resolver, DocumentsContract.buildTreeDocumentUri(StreamProvider.AUTHORITY, "folder"))
        val name = AutoBackupFiles.writeToFolder(folder, byteArrayOf(1, 2, 3), now)
        assertArrayEquals(byteArrayOf(1, 2, 3), provider.stored(name))
        // Each retry would otherwise add an empty file that Settings lists as a recent backup.
        provider.refuseWrites = true
        for (second in 1L..3L) assertThrows(FileNotFoundException::class.java) { AutoBackupFiles.writeToFolder(folder, byteArrayOf(4), now.plusSeconds(second)) }
        assertEquals(setOf(name), provider.files.keys.toSet())
        assertEquals(4, provider.created)
    }

    @Test fun aJobThatNeverWritesLeavesTheChosenFileAlone() {
        val provider = StreamProvider(true); val resolver = provider.resolver(context)
        assertThrows(FileCrypt.Cancelled::class.java) {
            FileCrypt.encrypt(resolver, Uri.fromFile(File(directory, "unused.bin")), provider.add("new.age"), Age.generateIdentity(), { true }) {}
        }
        assertThrows(FileNotFoundException::class.java) {
            FileCrypt.encrypt(resolver, Uri.fromFile(File(directory, "missing.bin")), provider.add("new.age"), Age.generateIdentity(), { false }) {}
        }
        assertEquals(0, provider.deletions); assertEquals(0, provider.writeAttempts)
    }

    @Test fun cancellingBeforeOpeningKeepsAnExistingTarget() {
        val target = File(directory, "existing.bin").apply { writeBytes(byteArrayOf(1, 2, 3)) }
        assertThrows(FileCrypt.Cancelled::class.java) {
            FileCrypt.encrypt(context.contentResolver, Uri.fromFile(File(directory, "unused.bin")), Uri.fromFile(target), Age.generateIdentity(), { true }) {}
        }
        assertArrayEquals(byteArrayOf(1, 2, 3), target.readBytes())
    }

    @Test fun encryptsAndDecryptsLargeFiles() {
        val identity = Age.generateIdentity()
        val plain = File(directory, "plain.bin").apply { writeBytes(ByteArray(5 * CHUNK + 123) { (it * 13).toByte() }) }
        val sealed = File(directory, "plain.bin.age"); val opened = File(directory, "opened.bin")
        var read = 0L
        FileCrypt.encrypt(context.contentResolver, Uri.fromFile(plain), Uri.fromFile(sealed), identity, { false }) { read = it }
        assertEquals(plain.length(), read)
        assertTrue(String(sealed.readBytes().copyOf(21)) == "age-encryption.org/v1")
        FileCrypt.check(context.contentResolver, Uri.fromFile(sealed), listOf(identity))
        FileCrypt.decrypt(context.contentResolver, Uri.fromFile(sealed), Uri.fromFile(opened), listOf(identity), { false }) {}
        assertArrayEquals(plain.readBytes(), opened.readBytes())
    }

    @Test fun newFilesAreNeverEncryptedToAClassicKey() {
        // The screen offers only post-quantum keys; this is the check behind it. The chosen destination is left as it was.
        val classic = "AGE-SECRET-KEY-1EGTZVFFV20835NWYV6270LXYVK2VKNX2MMDKWYKLMGR48UAWX40Q2P2LM0"
        val plain = File(directory, "classic-plain.bin").apply { writeBytes(ByteArray(100) { it.toByte() }) }; val target = File(directory, "classic.age").apply { writeBytes(ByteArray(0)) }
        var opened = false
        assertThrows(IllegalArgumentException::class.java) {
            FileCrypt.encrypt(context.contentResolver, Uri.fromFile(plain), Uri.fromFile(target), classic, { false }, { opened = true }) {}
        }
        assertFalse(opened); assertTrue(target.exists()); assertEquals(0, target.length())
        // A file someone encrypted to the classic key still opens.
        val sealed = File(directory, "classic-sealed.age").apply { writeBytes(InstrumentationRegistry.getInstrumentation().context.assets.open("classic-1000.age").readBytes()) }
        val out = File(directory, "classic-out.bin").apply { writeBytes(ByteArray(0)) }
        FileCrypt.check(context.contentResolver, Uri.fromFile(sealed), listOf(classic))
        FileCrypt.decrypt(context.contentResolver, Uri.fromFile(sealed), Uri.fromFile(out), listOf(Age.generateIdentity(), classic), { false }) {}
        assertArrayEquals(ByteArray(1000) { (it * 31 + 7).toByte() }, out.readBytes())
    }

    @Test fun failedOrCancelledOutputIsEmptied() {
        val identity = Age.generateIdentity()
        val plain = File(directory, "plain.bin").apply { writeBytes(ByteArray(3 * CHUNK) { it.toByte() }) }
        val sealed = File(directory, "sealed.age")
        FileCrypt.encrypt(context.contentResolver, Uri.fromFile(plain), Uri.fromFile(sealed), identity, { false }) {}
        // Damage the last chunk: the first chunks decrypt and are written before the damage is found.
        val damaged = File(directory, "damaged.age").apply { writeBytes(sealed.readBytes().also { it[it.size - 5] = (it[it.size - 5].toInt() xor 1).toByte() }) }
        val out = File(directory, "out.bin")
        val e = assertThrows(AgeException::class.java) { FileCrypt.decrypt(context.contentResolver, Uri.fromFile(damaged), Uri.fromFile(out), listOf(identity), { false }) {} }
        assertEquals(AgeException.Kind.damaged, e.kind)
        assertTrue("no plaintext left behind", !out.exists() || out.length() == 0L)
        val cancelled = File(directory, "cancelled.bin")
        assertThrows(FileCrypt.Cancelled::class.java) { FileCrypt.decrypt(context.contentResolver, Uri.fromFile(sealed), Uri.fromFile(cancelled), listOf(identity), { true }) {} }
        assertTrue(!cancelled.exists() || cancelled.length() == 0L)
        // A small file is read in full before any plaintext is written, so a stop that lands after the last read must still discard the output.
        val small = File(directory, "small.age"); File(directory, "small.bin").writeBytes(ByteArray(1000) { 7 })
        FileCrypt.encrypt(context.contentResolver, Uri.fromFile(File(directory, "small.bin")), Uri.fromFile(small), identity, { false }) {}
        val late = File(directory, "late.bin"); var stop = false
        assertThrows(FileCrypt.Cancelled::class.java) { FileCrypt.decrypt(context.contentResolver, Uri.fromFile(small), Uri.fromFile(late), listOf(identity), { stop }) { if (it >= small.length()) stop = true } }
        assertTrue("late stop leaves nothing", !late.exists() || late.length() == 0L)
        assertEquals(AgeException.Kind.noMatch, assertThrows(AgeException::class.java) { FileCrypt.check(context.contentResolver, Uri.fromFile(sealed), listOf(Age.generateIdentity())) }.kind)
    }

    @Test fun recoveryMustBeRecordedBeforeAnyPlaintextIsWritten() {
        val identity = Age.generateIdentity()
        val plain = File(directory, "before-journal.bin").apply { writeText("synthetic secret") }
        val sealed = File(directory, "before-journal.age")
        FileCrypt.encrypt(context.contentResolver, Uri.fromFile(plain), Uri.fromFile(sealed), identity, { false }) {}
        val out = File(directory, "journal-refused.bin")
        assertThrows(java.io.IOException::class.java) {
            FileCrypt.decrypt(context.contentResolver, Uri.fromFile(sealed), Uri.fromFile(out), listOf(identity), { false },
                { throw java.io.IOException("Recovery journal unavailable") }) {}
        }
        assertTrue(!out.exists() || out.length() == 0L)
    }

    @Test fun aProviderIgnoringTruncationIsNotReportedAsCleaned() {
        val file = File(directory, "provider-kept-plaintext.bin").apply { writeText("synthetic plaintext") }
        val authority = "app.passvault.test.ignore-truncation"
        val provider = WriteRefusingProvider(file, file, false, ignoreTruncation = true)
        provider.attachInfo(context, ProviderInfo().apply { this.authority = authority })
        val uri = DocumentsContract.buildDocumentUri(authority, "existing")
        assertFalse(FileCrypt.discard(ContentResolver.wrap(provider), uri))
        assertEquals("synthetic plaintext", file.readText())
    }

    @Test fun aStreamedAliasCannotDestroyTheSource() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val file = File(context.cacheDir, "encryption-review-alias.bin")
        val original = ByteArray(4096) { (it % 251 + 1).toByte() }
        file.writeBytes(original)
        try {
            val provider = object : ContentProvider() {
                override fun onCreate() = true
                override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
                    if (DocumentsContract.getDocumentId(uri) == "streamed-source") {
                        check(mode == "r")
                        val snapshot = file.readBytes()
                        val pipe = ParcelFileDescriptor.createPipe()
                        Thread {
                            try { ParcelFileDescriptor.AutoCloseOutputStream(pipe[1]).use { it.write(snapshot) } }
                            catch (_: java.io.IOException) { }
                        }.start()
                        return pipe[0]
                    }
                    return ParcelFileDescriptor.open(file, ParcelFileDescriptor.parseMode(mode))
                }
                override fun getType(uri: Uri) = "application/octet-stream"
                override fun query(uri: Uri, projection: Array<out String>?, selection: String?, selectionArgs: Array<out String>?, sortOrder: String?): Cursor? = null
                override fun insert(uri: Uri, values: ContentValues?): Uri? = throw UnsupportedOperationException()
                override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?) = throw UnsupportedOperationException()
                override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?) = throw UnsupportedOperationException()
            }
            val first = "app.passvault.review.stream"
            val second = "app.passvault.review.local"
            provider.attachInfo(context, ProviderInfo().apply { authority = "$first;$second" })
            val resolver = ContentResolver.wrap(provider)
            val source = DocumentsContract.buildDocumentUri(first, "streamed-source")
            val target = DocumentsContract.buildDocumentUri(second, "local-target")
            assertFalse(FileCrypt.sameDocument(source, target))
            val identity = Age.generateIdentity()
            assertThrows(FileCrypt.UnsafeTarget::class.java) {
                FileCrypt.encrypt(resolver, source, target, identity, { false }) {}
            }
            assertArrayEquals(original, file.readBytes())
            assertThrows(FileCrypt.UnsafeTarget::class.java) {
                FileCrypt.decrypt(resolver, source, target, listOf(identity), { false }) {}
            }
            assertArrayEquals(original, file.readBytes())
        } finally { file.delete() }
    }

    /** A provider that can read and delete its document, but cannot open it for writing (permissions, quota or a transient failure). */
    private class WriteRefusingProvider(private val source: File, private val file: File, private val nullOnWrite: Boolean, private val ignoreTruncation: Boolean = false,
        private val allowWrites: Boolean = false) : TestDocumentProvider() {
        var writeAttempts = 0
        var deletions = 0
        override fun onCreate() = true
        override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor? {
            if (DocumentsContract.getDocumentId(uri) == "source") {
                check(mode == "r")
                return ParcelFileDescriptor.open(source, ParcelFileDescriptor.MODE_READ_ONLY)
            }
            if (mode != "r") {
                writeAttempts++
                if (allowWrites) {
                    assertEquals("rw", mode)
                    return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_WRITE)
                }
                if (ignoreTruncation) return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_WRITE_ONLY)
                if (nullOnWrite) return null
                throw FileNotFoundException("Cannot open destination for writing.")
            }
            return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        }
        override fun call(method: String, arg: String?, extras: Bundle?): Bundle {
            check(method == "android:deleteDocument")
            if (ignoreTruncation) throw UnsupportedOperationException("Deletion is not supported")
            deletions++; check(file.delete())
            return Bundle()
        }
    }

    /** Keeps files in memory and passes them through pipes, as an app for a cloud drive does. A file is stored once its stream ends well. */
    private class StreamProvider(private val refuseReadWrite: Boolean, private val reportsSize: Boolean = true) : TestDocumentProvider() {
        val files: MutableMap<String, ByteArray> = java.util.concurrent.ConcurrentHashMap()
        val offline = mutableSetOf<String>()
        val failed = CountDownLatch(1)
        @Volatile var stalled = false
        var refuseWrites = false
        var writeAttempts = 0
        var created = 0
        var deletions = 0
        /** Keeps the reading ends open: a collected one closes its pipe, and the blocked write would fail instead. */
        private val unread = mutableListOf<ParcelFileDescriptor>()
        private val uploads = java.util.concurrent.ConcurrentHashMap<String, Thread>()

        fun resolver(context: android.content.Context): ContentResolver {
            attachInfo(context, ProviderInfo().apply { authority = AUTHORITY })
            return ContentResolver.wrap(this)
        }
        fun add(name: String, content: ByteArray = byteArrayOf()): Uri { files[name] = content; return DocumentsContract.buildDocumentUri(AUTHORITY, name) }
        /** What is stored once the upload is over. */
        fun stored(name: String): ByteArray? { uploads[name]?.join(5000); return files[name] }

        override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
            localFile(uri, mode)?.let { return it }
            val name = DocumentsContract.getDocumentId(uri); val content = files[name] ?: throw FileNotFoundException(name)
            val pipe = ParcelFileDescriptor.createReliablePipe()
            if (mode == "r") {
                Thread { runCatching { ParcelFileDescriptor.AutoCloseOutputStream(pipe[1]).use { if (name !in offline) it.write(content) } } }.start()
                return pipe[0]
            }
            if (refuseReadWrite && mode.startsWith("rw")) throw UnsupportedOperationException("Mode $mode is not supported")
            writeAttempts++
            if (refuseWrites) throw FileNotFoundException("The drive is full.")
            if (stalled) { unread += pipe[0]; return pipe[1] }
            uploads[name] = Thread {
                // Reading to the end throws if the writer reported an error.
                try { val all = ParcelFileDescriptor.AutoCloseInputStream(pipe[0]).use { it.readBytes() }; files.computeIfPresent(name) { _, _ -> all } }
                catch (_: java.io.IOException) { failed.countDown() }
            }.apply { start() }
            return pipe[1]
        }
        override fun query(uri: Uri, projection: Array<out String>?, selection: String?, selectionArgs: Array<out String>?, sortOrder: String?): Cursor {
            val name = DocumentsContract.getDocumentId(uri)
            return android.database.MatrixCursor(projection).apply { files[name]?.let { addRow(arrayOf<Any?>(name, if (reportsSize) it.size.toLong() else null)) } }
        }
        override fun call(method: String, arg: String?, extras: Bundle?): Bundle {
            @Suppress("DEPRECATION") val uri = extras!!.getParcelable<Uri>("uri")!!
            if (method == "android:createDocument") {
                created++
                return Bundle().apply { putParcelable("uri", add(extras.getString(DocumentsContract.Document.COLUMN_DISPLAY_NAME)!!)) }
            }
            check(method == "android:deleteDocument"); deletions++; files.remove(DocumentsContract.getDocumentId(uri))
            return Bundle()
        }
        companion object { const val AUTHORITY = "app.passvault.test.stream" }
    }

    /** Serves one file through [android.os.storage.StorageManager.openProxyFileDescriptor]. */
    private class ProxyProvider(private val context: android.content.Context, val file: File) : TestDocumentProvider() {
        var deletable = true
        @Volatile var peak = 0L
        private val thread = android.os.HandlerThread("proxy").apply { start() }
        fun close() { thread.quitSafely() }
        fun resolver(context: android.content.Context): ContentResolver {
            attachInfo(context, ProviderInfo().apply { authority = AUTHORITY })
            return ContentResolver.wrap(this)
        }
        fun create(): Uri { file.writeBytes(byteArrayOf()); peak = 0; return DocumentsContract.buildDocumentUri(AUTHORITY, "proxied") }
        override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
            localFile(uri, mode)?.let { return it }
            if (mode == "r") return ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
            if (mode != "rw") throw FileNotFoundException("Only rw")
            val access = java.io.RandomAccessFile(file, "rw")
            return context.getSystemService(android.os.storage.StorageManager::class.java).openProxyFileDescriptor(ParcelFileDescriptor.MODE_READ_WRITE,
                object : android.os.ProxyFileDescriptorCallback() {
                    override fun onGetSize() = access.length()
                    override fun onRead(offset: Long, size: Int, data: ByteArray): Int { access.seek(offset); return access.read(data, 0, size).coerceAtLeast(0) }
                    override fun onWrite(offset: Long, size: Int, data: ByteArray): Int { access.seek(offset); access.write(data, 0, size); peak = access.length(); return size }
                    override fun onFsync() {}
                    override fun onRelease() { access.close() }
                }, android.os.Handler(thread.looper))
        }
        override fun call(method: String, arg: String?, extras: Bundle?): Bundle {
            if (!deletable) throw UnsupportedOperationException("Deletion is not supported")
            check(method == "android:deleteDocument" && file.delete())
            return Bundle()
        }
        companion object { const val AUTHORITY = "app.passvault.test.proxy" }
    }

    private abstract class TestDocumentProvider : ContentProvider() {
        /** A wrapped resolver sends file URIs to its provider too. */
        protected fun localFile(uri: Uri, mode: String): ParcelFileDescriptor? =
            if (uri.scheme == "file") ParcelFileDescriptor.open(File(uri.path!!), ParcelFileDescriptor.parseMode(mode)) else null
        override fun onCreate() = true
        override fun getType(uri: Uri) = "application/octet-stream"
        override fun query(uri: Uri, projection: Array<out String>?, selection: String?, selectionArgs: Array<out String>?, sortOrder: String?): Cursor? = null
        override fun insert(uri: Uri, values: ContentValues?): Uri? = throw UnsupportedOperationException()
        override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?) = throw UnsupportedOperationException()
        override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?) = throw UnsupportedOperationException()
    }
}
