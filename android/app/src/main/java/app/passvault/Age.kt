package app.passvault

import app.passvault.golang.agelib.Agelib
import app.passvault.golang.agelib.Sink
import app.passvault.golang.agelib.Source
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream

/** Why an age file could not be decrypted. */
class AgeException(val kind: Kind) : Exception(kind.name) {
    enum class Kind {
        /** Not an age file. */ notAge,
        /** Encrypted to other keys. */ noMatch,
        /** Protected with a passphrase, which PassVault does not open. */ passphrase,
        /** An age file that was changed or cut short. */ damaged,
    }
}

/**
 * age file encryption (age-encryption.org) by the official library, filippo.io/age. `agelib/` in this repository binds it for the app;
 * this only connects the app's streams to it. Nothing here or there does cryptography of its own.
 *
 * The library is native code, loaded at the first call and used only to encrypt, decrypt and make keys. Opening the vault does not need
 * it: [AgeKey] recognises keys without it. Call these off the main thread.
 */
object Age {
    /** The largest part read or handed over at once. */
    private const val PART = 64 * 1024

    /** A new post-quantum secret key (`AGE-SECRET-KEY-PQ-1…`), as `age-keygen` makes it. */
    fun generateIdentity(): String = native { Agelib.generateIdentity() }
    /** The public key (`age1pq1…`) of a post-quantum [identity]. A classic key is refused: it only opens files. */
    fun recipient(identity: String): String = native { Agelib.recipient(canonical(identity)) }

    /** Encrypts [input] to [recipient], a post-quantum public key. Neither stream is closed. */
    fun encrypt(input: InputStream, output: OutputStream, recipient: String) = streams(input, output) { source, sink -> Agelib.encrypt(source, sink, recipient) }
    /**
     * Decrypts an age file, binary or ASCII-armored, with whichever of [identities] it was encrypted to. Each part is written once it is
     * authenticated, so after an [AgeException] of kind `damaged`, or any other failure, [output] may hold the beginning: discard it.
     */
    fun decrypt(input: InputStream, output: OutputStream, identities: List<String>) =
        streams(input, output) { source, sink -> opened(Agelib.decrypt(source, sink, lines(identities))) }
    /** Reads only the header: throws as [decrypt] would when the file is not age, is for other keys, or its header was changed. */
    fun checkHeader(input: InputStream, identities: List<String>) = streams(input, null, fillPart = false) { source, _ -> opened(Agelib.check(source, lines(identities))) }

    /** Throws unless [outcome] is that the file opened. */
    private fun opened(outcome: Long) = when (outcome) {
        Agelib.Opened -> Unit
        Agelib.NotAge -> throw AgeException(AgeException.Kind.notAge)
        Agelib.NoMatch -> throw AgeException(AgeException.Kind.noMatch)
        Agelib.Passphrase -> throw AgeException(AgeException.Kind.passphrase)
        else -> throw AgeException(AgeException.Kind.damaged)
    }
    /** Bech32 allows a key in lower case; the official library reads only the upper case it writes. */
    private fun canonical(identity: String) = AgeKey.trim(identity).uppercase()
    /** One key on each line. The library takes having none for a mistake; here it means that nothing in the vault opens the file. */
    private fun lines(identities: List<String>) =
        if (identities.isEmpty()) throw AgeException(AgeException.Kind.noMatch) else identities.joinToString("\n", transform = ::canonical)

    /** Runs [body] with the two streams as the library takes them. What a stream throws (a full drive, a cancelled job) is thrown here as it was. */
    private fun streams(input: InputStream, output: OutputStream?, fillPart: Boolean = true, body: (Source, Sink) -> Unit) {
        var failure: Throwable? = null
        // Go only needs to know that a call failed, not why: an exception of the app's own is kept here instead of crossing over.
        fun <T> kept(call: () -> T): T = try { call() } catch (e: Throwable) { failure = failure ?: e; throw IOException("The app's stream failed.") }
        // The library copies the array it is given, so the same one is used for each full part, and wiped: it holds the file's contents.
        val part = ByteArray(PART)
        var lastShortPart: ByteArray? = null
        val source = Source { kept {
            lastShortPart?.fill(0)
            lastShortPart = null
            var size = 0
            // A header check hands over each read as it arrives, even when the rest of the file is still downloading.
            do {
                val n = input.read(part, size, part.size - size)
                if (n < 0) break
                if (n == 0) {
                    val byte = input.read()
                    if (byte < 0) break
                    part[size++] = byte.toByte()
                } else {
                    size += n
                }
            } while (fillPart && size < part.size)
            if (size == part.size) part else part.copyOf(size).also { lastShortPart = it }
        } }
        val sink = Sink { bytes -> kept { try { output!!.write(bytes) } finally { bytes.fill(0) } } }
        try { native { body(source, sink) } }
        catch (e: Throwable) { throw failure ?: e }
        finally { part.fill(0); lastShortPart?.fill(0) }
        // The library reports every failure of a stream; should it ever miss one, the file must still not count as done.
        failure?.let { throw it }
    }

    /** Runs [call] into the library. One that cannot be loaded is an ordinary failure of the file job, not a crash. */
    private fun <T> native(call: () -> T): T = try { call() } catch (e: LinkageError) { throw IOException("The age library could not be loaded.", e) }
}
