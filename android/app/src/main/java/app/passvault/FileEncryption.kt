package app.passvault

import android.content.ContentResolver
import android.net.Uri
import android.os.CancellationSignal
import android.os.OperationCanceledException
import android.os.ParcelFileDescriptor
import android.system.Os
import android.system.OsConstants
import android.system.StructStat
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import java.io.FilterInputStream
import kotlinx.coroutines.Dispatchers
import java.io.FileDescriptor
import java.io.FileNotFoundException
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.time.Instant
import java.time.ZoneOffset
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.coroutines.EmptyCoroutineContext

/** The stored label of the field that holds a file-encryption key (an age identity). Kept in English, shown translated. */
const val AGE_KEY_LABEL = "age secret key"

/**
 * A file-encryption key is an ordinary secure note with one password field labelled [AGE_KEY_LABEL] holding an age identity, so it moves
 * with backups and phone transfers like any entry, and other PassVault apps (iOS, older Android) keep and show it as a note.
 */
val VaultRecord.ageIdentity: String? get() =
    if (type != RecordType.note) null else fields.firstOrNull { it.kind == FieldKind.password && it.label == AGE_KEY_LABEL }?.value?.let(AgeKey::trim)?.takeIf(AgeKey::isIdentity)

object FileKeys {
    /** Hidden metadata (kept by backups, transfers and iOS) holding when the key was added. */
    const val CREATED = "fileKeyCreated"
    /** The vault's file keys, newest first. All of them open files; only [forEncryption] makes new ones. */
    fun of(records: List<VaultRecord>): List<VaultRecord> = records.filter { it.ageIdentity != null }.sortedByDescending { created(it) }
    /**
     * The key new files are encrypted to, and the one whose public key is shared: the newest post-quantum key, or null when the vault
     * has none. A classic X25519 key only opens files, because a file is kept for years and a future quantum computer could open it.
     */
    fun forEncryption(records: List<VaultRecord>): VaultRecord? = of(records).firstOrNull { isPostQuantum(it) }
    fun isPostQuantum(record: VaultRecord) = record.ageIdentity?.let(AgeKey::isPostQuantum) == true
    /** What adding a key changed, to tell the user. */
    enum class Added {
        /** New files are now encrypted to it: the vault had no post-quantum key. */ forEncryption,
        /** It only opens files; new files keep using the key they used. */ forOpening,
        /** It is a classic key and the vault has no post-quantum one, so files still cannot be encrypted. */ needsPostQuantum,
    }
    fun added(record: VaultRecord, existing: List<VaultRecord>): Added = when {
        forEncryption(existing) != null -> Added.forOpening
        isPostQuantum(record) -> Added.forEncryption
        else -> Added.needsPostQuantum
    }
    /**
     * When the key was added. Not `updatedAt`: moving an old key to a group or starring it must not make it the active key again (after
     * rotating away from a key that leaked, say). Falls back to `updatedAt` only for a key entry without the stamp.
     */
    fun created(record: VaultRecord): Instant {
        val stamp = record.legacy[CREATED] ?: record.updatedAt
        return runCatching { parseStamp(stamp) }.getOrDefault(Instant.EPOCH)
    }

    private val offsetStamp = Regex(
        """([0-9]{4}|-[0-9]{4,10}|\+[0-9]{5,10})(-[0-9]{2}-[0-9]{2}[Tt][0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]{0,9})?)([+-][0-9]{2}:[0-9]{2}(?::[0-9]{2})?)"""
    )

    private fun parseStamp(stamp: String): Instant {
        if (stamp.endsWith('Z', ignoreCase = true)) return Instant.parse(stamp)
        val (yearText, dateAndTime, offset) = offsetStamp.matchEntire(stamp)?.destructured ?: return Instant.EPOCH
        val year = yearText.toLong()
        if (year == 0L && yearText.startsWith('-')) return Instant.EPOCH
        // Android 11's Instant.parse only reads Z. Parse in a 400-year Gregorian cycle so the local date stays in range,
        // then apply both the year shift and the offset before Instant checks the resulting UTC timestamp.
        val cycleYear = Math.floorMod(year, 400L).toString().padStart(4, '0')
        val local = Instant.parse("$cycleYear${dateAndTime}Z")
        val cycleSeconds = Math.floorDiv(year, 400L) * (146_097L * 86_400L)
        return Instant.ofEpochSecond(local.epochSecond + cycleSeconds - ZoneOffset.of(offset).totalSeconds, local.nano.toLong())
    }
    fun record(name: String, identity: String, notes: String, now: Instant = Instant.now()) = VaultRecord(name = name, type = RecordType.note, updatedAt = now.toString(),
        fields = listOf(VaultField(kind = FieldKind.password, label = AGE_KEY_LABEL, value = AgeKey.trim(identity)), VaultField(kind = FieldKind.note, label = "Notes", value = notes)),
        legacy = mapOf(CREATED to now.toString()))
    /**
     * A key created to encrypt new files. It is stamped after the newest of [existing] even when the clock is behind it (set back, or a
     * restored key stamped in the future), so creating a key always rotates to it.
     */
    fun newKey(name: String, identity: String, notes: String, existing: List<VaultRecord>, now: Instant = Instant.now()): VaultRecord {
        val added = existing.maxOfOrNull(::created)?.plusMillis(1)?.takeIf { it > now } ?: now
        return record(name, identity, notes, now).let { it.copy(legacy = it.legacy + (CREATED to added.toString())) }
    }
    /**
     * A key pasted in (from age-keygen, say) to open files encrypted to it. It does not take over encryption: it is stamped just before
     * the oldest of [existing] (the vault's keys), so new files keep using the current key. It is used for new files only when it is the
     * vault's only post-quantum key; a classic key never is ([forEncryption]).
     */
    fun imported(name: String, identity: String, notes: String, existing: List<VaultRecord>, now: Instant = Instant.now()): VaultRecord {
        val added = existing.minOfOrNull(::created)?.minusMillis(1) ?: now
        return record(name, identity, notes, now).let { it.copy(legacy = it.legacy + (CREATED to added.toString())) }
    }
    /**
     * [result] (what an import would leave in the vault) plus every key of [before] whose secret it no longer holds: an import, even a
     * full replacement from an older backup, must never delete a file key, since files encrypted to it could never be opened again. A
     * kept key whose id the import reused (for another secret, or another entry) gets a new id. Deleting a key stays a deliberate act.
     */
    fun keepKeys(before: List<VaultRecord>, result: List<VaultRecord>): List<VaultRecord> {
        val secrets = result.mapNotNull { it.ageIdentity?.uppercase() }.toSet(); val ids = result.map { it.id }.toSet()
        val lost = before.filter { it.ageIdentity?.uppercase()?.let { s -> s !in secrets } == true }
        return if (lost.isEmpty()) result else result + lost.map { if (it.id in ids) it.copy(id = java.util.UUID.randomUUID().toString()) else it }
    }
    /**
     * Gives every key entry without a creation stamp one, from its `updatedAt` as it is now: entries made by earlier builds, by hand on
     * iOS, or restored from such backups. Run whenever records are loaded or saved, so the stamp exists before an edit can bump
     * `updatedAt`. Returns [records] itself when nothing needed stamping.
     */
    fun stamp(records: List<VaultRecord>): List<VaultRecord> {
        if (records.none { it.ageIdentity != null && CREATED !in it.legacy }) return records
        return records.map { if (it.ageIdentity != null && CREATED !in it.legacy) it.copy(legacy = it.legacy + (CREATED to created(it).toString())) else it }
    }
    /**
     * Identifies a key's secret without revealing it, to remember which keys the last backup held (kept in ordinary preferences).
     * The secret is 256 random bits, so its hash cannot be reversed or guessed.
     */
    fun fingerprint(identity: String): String = java.security.MessageDigest.getInstance("SHA-256")
        .digest("PassVault/file-key/v1\n${AgeKey.trim(identity).uppercase()}".toByteArray()).take(16).joinToString("") { "%02x".format(it) }
    /**
     * Whether a key is not in the last encrypted backup, so it exists only on this phone. [backedUp] holds the fingerprints of the keys
     * that backup contained; it compares the secrets themselves, so a key whose secret was replaced (on iOS, say) counts as new. A
     * backup made before fingerprints were recorded ([backedUp] null) cannot establish which secrets it held: request a fresh backup.
     */
    fun needsBackup(keys: List<VaultRecord>, lastBackup: Instant?, backedUp: Set<String>?): Boolean {
        if (keys.isEmpty()) return false
        return lastBackup == null || backedUp == null || keys.any { fingerprint(it.ageIdentity!!) !in backedUp }
    }
    /** `report.pdf` → `report.pdf.age`. */
    fun encryptedName(original: String?) = (original?.takeIf { it.isNotBlank() } ?: "file") + ".age"
    /** `report.pdf.age` → `report.pdf`; a name without `.age` gets `.decrypted` added instead, so the copy never replaces the original. */
    fun decryptedName(encrypted: String?): String {
        val name = encrypted?.takeIf { it.isNotBlank() } ?: "file"
        return name.takeIf { it.endsWith(".age", ignoreCase = true) && it.length > 4 }?.dropLast(4) ?: "$name.decrypted"
    }
}

/** Progress of a file being encrypted or decrypted; [total] is null when the provider does not report the size. */
data class FileProgress(val decrypting: Boolean, val done: Long, val total: Long?)

/** File encryption between the app's own document pickers' URIs. Runs on a background thread; [progress] gets the bytes read so far. */
object FileCrypt {
    class Picked(val uri: Uri, val name: String?, val size: Long?)
    class Cancelled : Exception("Cancelled.")
    /** The job failed or was cancelled and its partial output could not be emptied or deleted: the user must remove it. */
    class LeftBehind(cause: Exception, val changedTarget: Boolean = false) : Exception("Partial output could not be removed.", cause)
    /**
     * Whether two URIs name the same document, so a job never writes over its own source (truncating it before it is read). The save
     * picker normally creates a new document, but a provider may let the user pick the existing one.
     */
    fun sameDocument(a: Uri, b: Uri): Boolean = a == b || (a.authority == b.authority && runCatching {
        DocumentsContract.getDocumentId(a) == DocumentsContract.getDocumentId(b)
    }.getOrDefault(false))
    /** The target is the source itself: nothing was written, and it must not be discarded. */
    class SameFile : Exception("The target is the source.")
    class UnsafeTarget : Exception("Choose a new, empty destination file.")
    fun describe(resolver: ContentResolver, uri: Uri, cancellation: ReadCancellation? = null): Picked = runCatching {
        resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null, cancellation?.signal)?.use { c ->
            if (!c.moveToFirst()) null else Picked(uri, c.getString(0), if (c.isNull(1)) null else c.getLong(1))
        }
    }.getOrNull() ?: Picked(uri, null, null)

    /** Cancels a provider request and closes the streams it has open, which wakes a read or write already in progress. */
    class ReadCancellation {
        internal val signal = CancellationSignal()
        private val stopped = AtomicBoolean()
        private val streams = mutableListOf<AutoCloseable>()
        val cancelled: Boolean get() = stopped.get()

        init { signal.setOnCancelListener { synchronized(streams) { streams.forEach { runCatching { it.close() } } } } }

        fun cancel() {
            if (stopped.compareAndSet(false, true)) {
                // Closing a provider stream and notifying the provider may involve IPC.
                Dispatchers.IO.dispatch(EmptyCoroutineContext) { signal.cancel() }
            }
        }

        fun check() { if (cancelled) throw Cancelled() }

        /** Runs [body], closing [stream] if cancelled meanwhile. Returns only after such a close has finished. */
        internal fun <T> closing(stream: AutoCloseable, body: () -> T): T {
            synchronized(streams) { streams += stream }
            // A cancellation that came before the line above did not close it.
            try { check(); return body() } finally { synchronized(streams) { streams -= stream } }
        }
    }

    /** Encrypts to the public key of [identity]. A classic key is refused before touching the destination. */
    fun encrypt(resolver: ContentResolver, from: Uri, to: Uri, identity: String, cancelled: () -> Boolean, onOpened: () -> Unit = {},
        readCancellation: ReadCancellation? = null, progress: (Long) -> Unit) {
        require(AgeKey.isPostQuantum(identity)) { "New files need a post-quantum key." }
        write(resolver, from, to, cancelled, onOpened, readCancellation) { input, output ->
            Age.encrypt(Counting(input, cancelled, progress), output, Age.recipient(identity))
        }
    }

    /** Authenticates the header before any output is chosen. */
    fun check(resolver: ContentResolver, uri: Uri, identities: List<String>, cancellation: ReadCancellation? = null) =
        withSource(resolver, uri, cancellation) { input, _ -> Age.checkHeader(input, identities) }

    fun decrypt(resolver: ContentResolver, from: Uri, to: Uri, identities: List<String>, cancelled: () -> Boolean, onOpened: () -> Unit = {},
        readCancellation: ReadCancellation? = null, progress: (Long) -> Unit) =
        write(resolver, from, to, cancelled, onOpened, readCancellation) { input, output ->
            Age.decrypt(Counting(input, cancelled, progress), output, identities)
        }

    private fun <T> withSource(resolver: ContentResolver, uri: Uri, cancellation: ReadCancellation?,
        body: (InputStream, FileDescriptor) -> T): T {
        try {
            cancellation?.check()
            val asset = resolver.openAssetFileDescriptor(uri, "r", cancellation?.signal) ?: throw FileNotFoundException()
            try {
                val input = asset.createInputStream()
                try {
                    val read = { body(input, asset.fileDescriptor) }
                    return if (cancellation == null) read() else cancellation.closing(input, read)
                } finally { runCatching { input.close() } }
            } finally {
                // Source I/O errors surface on read. A close failure must not undo an already completed output.
                runCatching { asset.close() }
            }
        } catch (e: Exception) {
            cancellation?.check()
            throw e
        }
    }

    private fun write(resolver: ContentResolver, from: Uri, to: Uri, cancelled: () -> Boolean, onOpened: () -> Unit,
        readCancellation: ReadCancellation?, body: (InputStream, OutputStream) -> Unit) {
        if (sameDocument(from, to)) throw SameFile()
        toDestination(resolver, to) { destination ->
            if (cancelled()) throw Cancelled()
            withSource(resolver, from, readCancellation) { input, source ->
                // Record the source identity before cancellation can close its descriptor.
                destination.write(Os.fstat(source), cancelled, onOpened, readCancellation) { output -> body(input, output) }
            }
        }
    }

    /**
     * Writes [bytes] as the whole of [uri] (a backup or transfer), under the same checks and clean-up as file encryption: a failure
     * leaves no partial file. [created]: the app made [uri] itself just now, so after a failure it is removed even if nothing was written,
     * rather than left looking like a backup.
     */
    fun writeWhole(resolver: ContentResolver, uri: Uri, bytes: ByteArray, created: Boolean = false, onOpened: () -> Unit = {}) =
        toDestination(resolver, uri, created) { it.write(null, { false }, onOpened, null) { output -> output.write(bytes) } }

    /** Runs [job] and, when it fails at any point, cleans up [uri]. Throws [LeftBehind] when written content could not be removed. */
    private fun toDestination(resolver: ContentResolver, uri: Uri, created: Boolean = false, job: (Destination) -> Unit) {
        val destination = Destination(resolver, uri, created)
        try { job(destination) } catch (e: Exception) { throw destination.cleanUp(e) }
    }

    /** A save target, and what is there to clean up if the job fails. */
    private class Destination(private val resolver: ContentResolver, private val uri: Uri, private val created: Boolean) {
        private var output: TargetOutput? = null
        private var isSource = false

        fun write(source: StructStat?, cancelled: () -> Boolean, onOpened: () -> Unit, cancellation: ReadCancellation?, body: (OutputStream) -> Unit) {
            // Before any open for writing: some providers replace a document as soon as it is opened or closed, whatever the mode.
            val empty = isEmpty(resolver, uri, cancellation) { refuseSource(source, it) }
            if (empty == false) throw UnsafeTarget()
            cancellation?.check()
            val target = open(empty == true, cancellation)
            try {
                val fd = target.fileDescriptor; val stat = Os.fstat(fd)
                refuseSource(source, stat)
                // Only a regular file's own descriptor tells its size. A stream relies on the check above having read the document.
                val regular = OsConstants.S_ISREG(stat.st_mode)
                if (if (regular) stat.st_size != 0L else empty != true) throw UnsafeTarget()
                // Even if a concurrent writer changes the file after a size check, our writes only append.
                if (regular) Os.fcntlInt(fd, OsConstants.F_SETFL, Os.fcntlInt(fd, OsConstants.F_GETFL, 0) or OsConstants.O_APPEND)
                val checked = TargetOutput(fd, regular, cancelled).also { output = it }
                val write = {
                    checked.checkSize()
                    onOpened()
                    body(checked)
                    checked.checkSize()
                    if (cancelled()) throw Cancelled()
                }
                // A provider that stopped reading blocks a write for good. A regular file never does, and stays open to be emptied.
                if (regular || cancellation == null) write() else cancellation.closing({ target.closeWithError("Cancelled.") }, write)
            } catch (e: Exception) {
                output?.empty()
                // Tells a provider that can listen not to keep what it received as a complete file.
                runCatching { target.closeWithError("Not finished.") }
                throw e
            }
            target.close()
        }

        /**
         * "rw" does not truncate. Providers may refuse it, since it implies a file on disk: those that stream get "w", once known empty.
         * Opening "w" can replace what another app wrote since that check: Android has no call that checks and opens in one step.
         */
        private fun open(knownEmpty: Boolean, cancellation: ReadCancellation?): ParcelFileDescriptor {
            try { resolver.openFileDescriptor(uri, "rw", cancellation?.signal)?.let { return it } }
            catch (e: OperationCanceledException) { throw e }
            catch (e: Exception) { if (!knownEmpty) throw e }
            if (!knownEmpty) throw FileNotFoundException()
            cancellation?.check()
            return resolver.openFileDescriptor(uri, "w", cancellation?.signal) ?: throw FileNotFoundException()
        }

        private fun refuseSource(source: StructStat?, target: StructStat) {
            if (source != null && OsConstants.S_ISREG(source.st_mode) && source.st_dev == target.st_dev && source.st_ino == target.st_ino) {
                isSource = true
                throw SameFile()
            }
        }

        /**
         * Cleans up after [e] and returns what to throw: [e], or [LeftBehind] when content remains. A file the user chose stays if nothing
         * was written to it, or if it could be emptied: it may have been theirs. Otherwise it is deleted by its URI, which cannot prove
         * that it still holds only this job's output: a change is noticed in a regular file, never in a stream.
         */
        fun cleanUp(e: Exception): Exception {
            val output = output
            return when {
                isSource -> e
                output == null || !output.dirty -> { if (created) removeUnused(); e }
                output.changed -> LeftBehind(e, changedTarget = true)
                discard(resolver, uri) -> e
                else -> LeftBehind(e)
            }
        }

        /** Deletes a file the app made and did not write to, unless it has content after all. */
        private fun removeUnused() {
            if (isEmpty(resolver, uri) != false) runCatching { DocumentsContract.deleteDocument(resolver, uri) }
        }
    }

    /** Writes to a destination that was empty. For a regular file, checks on each write that nobody else is writing to it. */
    private class TargetOutput(private val fd: FileDescriptor, private val regular: Boolean, private val cancelled: () -> Boolean) : OutputStream() {
        private var written = 0L
        /** Whether it may hold bytes written here. */
        var dirty = false
            private set
        /** Another writer changed it: it may hold their data, so it must not be removed. */
        var changed = false
            private set

        fun checkSize() { if (regular && Os.fstat(fd).st_size != written) { changed = true; throw UnsafeTarget() } }

        /** Empties a regular file after a failure, unless someone else changed it. Otherwise it stays [dirty]. */
        fun empty() {
            if (!dirty || !regular || changed) return
            try {
                checkSize()
                Os.ftruncate(fd, 0)
                val size = Os.fstat(fd).st_size
                if (size == 0L) dirty = false else if (size != written) changed = true
            } catch (_: Exception) { /* Not emptied: it stays dirty, and the document is removed instead. */ }
        }

        override fun write(b: Int) = write(byteArrayOf(b.toByte()), 0, 1)
        override fun write(b: ByteArray, off: Int, len: Int) {
            var offset = off
            var remaining = len
            while (remaining > 0) {
                if (cancelled()) throw Cancelled()
                checkSize()
                // Before the write: one that fails can still have passed on some bytes.
                dirty = true
                val count = Os.write(fd, b, offset, remaining)
                if (count <= 0) throw IOException("Could not write the destination.")
                written += count
                offset += count
                remaining -= count
            }
        }
    }

    /**
     * Whether [uri] has no content, or null when it cannot be read. [opened] gets its status once it is open for reading. A document that
     * streams nothing and reports no size counts as empty, since new ones in some storage apps look like that; so does an existing one whose
     * content its provider cannot fetch, without saying so.
     */
    private fun isEmpty(resolver: ContentResolver, uri: Uri, cancellation: ReadCancellation? = null, opened: (StructStat) -> Unit = {}): Boolean? = try {
        resolver.openAssetFileDescriptor(uri, "r", cancellation?.signal)?.use { asset ->
            val stat = Os.fstat(asset.fileDescriptor)
            opened(stat)
            if (OsConstants.S_ISREG(stat.st_mode) && stat.st_size > 0L) false
            else asset.createInputStream().use { input ->
                val read = { input.read() == -1 }
                (if (cancellation == null) read() else cancellation.closing(input, read)) && (describe(resolver, uri, cancellation).size ?: 0L) <= 0L
            }
        }
    } catch (e: Exception) { if (e is SameFile || e is Cancelled || e is OperationCanceledException) throw e else null }

    /** Empties and deletes [uri], whatever it holds by now; true when no content is left (it was emptied, deleted, or both). */
    fun discard(resolver: ContentResolver, uri: Uri): Boolean {
        val deleted = runCatching { DocumentsContract.deleteDocument(resolver, uri) }.getOrDefault(false)
        if (deleted) return true
        return runCatching {
            resolver.openOutputStream(uri, "wt")?.use {} != null && (resolver.openInputStream(uri)?.use { it.read() == -1 } == true)
        }.getOrDefault(false)
    }
    /**
     * Runs [job] (which writes the output) on [worker], then [accept]s it on the calling thread, where locking also happens, so nothing
     * can stop it between the last [cancelled] check and [accept]. The job removes its own output when it fails or stops itself; a
     * complete output that is never accepted (stopped after the job's last check, or the coroutine cancelled on its way back from
     * [worker]) is removed here with [discard]. Throws [LeftBehind] when that removal fails, except on coroutine cancellation, which is
     * rethrown unchanged (nobody is left to tell).
     */
    suspend fun guarded(worker: kotlin.coroutines.CoroutineContext, cancelled: () -> Boolean, discard: () -> Boolean, job: () -> Unit, accept: () -> Unit) {
        val written = java.util.concurrent.atomic.AtomicBoolean(false); var accepted = false
        try {
            kotlinx.coroutines.withContext(worker) { job(); written.set(true) }
            if (cancelled()) throw Cancelled()
            accepted = true
            accept()
        } catch (e: Exception) {
            if (written.get() && !accepted && !kotlinx.coroutines.withContext(kotlinx.coroutines.NonCancellable + worker) { discard() } && e !is kotlinx.coroutines.CancellationException) throw LeftBehind(e)
            throw e
        }
    }
    /** Deletes a file the user chose (the original of a file just encrypted); false when its app does not allow it. */
    fun delete(resolver: ContentResolver, uri: Uri) = runCatching { DocumentsContract.deleteDocument(resolver, uri) }.getOrDefault(false)

    private class Counting(input: InputStream, private val cancelled: () -> Boolean, private val progress: (Long) -> Unit) : FilterInputStream(input) {
        private var count = 0L
        override fun read(): Int = super.read().also { if (it >= 0) advance(1) }
        override fun read(b: ByteArray, off: Int, len: Int): Int = super.read(b, off, len).also { if (it > 0) advance(it) }
        private fun advance(n: Int) { if (cancelled()) throw Cancelled(); count += n; progress(count) }
    }
}
