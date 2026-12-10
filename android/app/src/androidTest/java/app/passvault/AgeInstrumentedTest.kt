package app.passvault

import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.security.MessageDigest
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.zip.InflaterInputStream

/** age encrypts files in parts of this size. */
internal const val CHUNK = 64 * 1024

/**
 * The official age library as the app uses it: on Android, through [Age]. The Go side has its own tests in agelib/; these cover what only
 * exists here: the native library for this processor, and the way between it and the app's streams.
 */
class AgeInstrumentedTest {
    private val assets = InstrumentationRegistry.getInstrumentation().context.assets
    private val classic = "AGE-SECRET-KEY-1EGTZVFFV20835NWYV6270LXYVK2VKNX2MMDKWYKLMGR48UAWX40Q2P2LM0"
    private fun plain(size: Int) = ByteArray(size) { (it * 31 + 7).toByte() }
    private fun seal(plain: ByteArray, identity: String) = ByteArrayOutputStream().also { Age.encrypt(ByteArrayInputStream(plain), it, Age.recipient(identity)) }.toByteArray()
    private fun open(sealed: ByteArray, vararg identities: String) = ByteArrayOutputStream().also { Age.decrypt(ByteArrayInputStream(sealed), it, identities.toList()) }.toByteArray()
    private fun kind(body: () -> Unit) = assertThrows(AgeException::class.java) { body() }.kind

    @Test fun officialTestKit() {
        val vectors = assets.list("")!!.mapNotNull { name -> runCatching { name to assets.open(name).use { it.readBytes() } }.getOrNull() }.filter { String(it.second.copyOf(minOf(8, it.second.size))) == "expect: " }
        assertTrue("${vectors.size} vectors", vectors.size > 140)
        var opened = 0
        val wrong = vectors.mapNotNull { (name, bytes) ->
            val split = (0 until bytes.size - 1).first { bytes[it] == '\n'.code.toByte() && bytes[it + 1] == '\n'.code.toByte() }
            val fields = String(bytes, 0, split).lines().groupBy({ it.substringBefore(": ") }, { it.substringAfter(": ") })
            var file = bytes.copyOfRange(split + 2, bytes.size); if ("compressed" in fields) file = InflaterInputStream(ByteArrayInputStream(file)).readBytes()
            val identities = fields["identity"] ?: listOf(classic)
            val out = ByteArrayOutputStream()
            val got = try { Age.decrypt(ByteArrayInputStream(file), out, identities); "opened" } catch (e: AgeException) { e.kind.name }
            val sum = MessageDigest.getInstance("SHA-256").digest(out.toByteArray()).joinToString("") { "%02x".format(it) }
            val expect = fields["expect"]!!.single()
            val right = when {
                "passphrase" in fields -> got != "opened"
                expect == "success" -> { opened++; got == "opened" && sum == fields["payload"]!!.single() }
                expect == "no match" -> got == "noMatch"
                expect == "HMAC failure" || expect == "payload failure" -> got == "damaged"
                else -> got == "notAge" || got == "damaged"
            }
            if (right) null else "$name: expected $expect, got $got"
        }
        assertEquals(emptyList<String>(), wrong); assertTrue("$opened opened", opened > 20)
    }

    @Test fun filesFromBeforeTheOfficialLibraryStillOpen() {
        val keys = assets.open("keys.txt").use { String(it.readBytes()) }.trim().lines()
        val files = assets.list("")!!.filter { it.endsWith(".age") }; assertEquals(10, files.size)
        for (name in files) assertArrayEquals(name, plain(name.substringAfter('-').removeSuffix(".age").toInt()), open(assets.open(name).use { it.readBytes() }, *keys.toTypedArray()))
    }

    @Test fun keysAreTheSpecifications() {
        val (identity, recipient) = assets.open("hybrid-key.txt").use { String(it.readBytes()) }.lines()
        assertEquals(recipient, Age.recipient(identity)); assertEquals(recipient, Age.recipient(" ${identity.lowercase()}\n"))
        val made = List(50) { Age.generateIdentity() }; assertEquals(50, made.toSet().size)
        for (key in made) { assertTrue(AgeKey.isIdentity(key)); assertTrue(AgeKey.isPostQuantum(key)); assertTrue(Age.recipient(key).startsWith("age1pq1")) }
        // PassVault never makes a file for a classic key, so it has no public key to give.
        val e = assertThrows(Exception::class.java) { Age.recipient(classic) }
        assertFalse("no key in an error", e.toString().contains(classic.takeLast(20), ignoreCase = true))
        val out = ByteArrayOutputStream()
        assertThrows(Exception::class.java) { Age.encrypt(ByteArrayInputStream(plain(10)), out, "age1zvkyg2lqzraa2lnjvqej32nkuu0ues2s82hzrye869xeexvn73equnujwj") }; assertEquals(0, out.size())
    }

    /** Every key the app takes for one must be one for the library, or a single odd entry would keep all other keys from opening files. */
    @Test fun theLibraryTakesEveryKeyTheAppRecognises() {
        val key = Age.generateIdentity(); val sealed = seal(plain(5), key)
        val odd = listOf(classic, classic.lowercase(), "\t\u0085$classic\u200B \r\n", key.lowercase(), assets.open("hybrid-key.txt").use { String(it.readBytes()) }.lines().first())
        for (other in odd) { assertTrue(other, AgeKey.isIdentity(other)); assertArrayEquals(plain(5), open(sealed, other, key)) }
    }

    @Test fun roundTripsAtEverySizeThatMatters() {
        val key = Age.generateIdentity()
        for (size in listOf(0, 1, 15, 16, 17, CHUNK - 17, CHUNK - 16, CHUNK - 1, CHUNK, CHUNK + 1, 2 * CHUNK - 1, 2 * CHUNK, 2 * CHUNK + 1, 3 * CHUNK + 17)) {
            val sealed = seal(plain(size), key); assertArrayEquals("$size bytes", plain(size), open(sealed, Age.generateIdentity(), key))
            assertFalse("never the same file twice", sealed.contentEquals(seal(plain(size), key)))
        }
        // Providers may hand out a file in small, uneven pieces.
        val sealed = seal(plain(2 * CHUNK + 5), key); var n = 0
        val uneven = object : InputStream() {
            val all = ByteArrayInputStream(sealed)
            override fun read() = all.read()
            override fun read(b: ByteArray, off: Int, len: Int) = all.read(b, off, minOf(len, 1 + n++ % 977))
        }
        val out = ByteArrayOutputStream(); Age.decrypt(uneven, out, listOf(key)); assertArrayEquals(plain(2 * CHUNK + 5), out.toByteArray())
    }

    @Test fun headerCheckDoesNotWaitForThePayload() {
        val key = Age.generateIdentity()
        val encrypted = seal(plain(CHUNK + 5), key)
        val text = String(encrypted, Charsets.ISO_8859_1)
        val headerEnd = text.indexOf('\n', text.indexOf("\n--- ") + 1) + 1
        val stream = object : InputStream() {
            private var position = 0
            override fun read(): Int {
                check(position < headerEnd) { "The provider has only delivered the header." }
                return encrypted[position++].toInt() and 0xFF
            }
            override fun read(b: ByteArray, off: Int, len: Int): Int {
                check(position < headerEnd) { "The provider has only delivered the header." }
                val size = minOf(11, len, headerEnd - position)
                encrypted.copyInto(b, off, position, position + size)
                position += size
                return size
            }
        }
        Age.checkHeader(stream, listOf(key))
    }

    @Test fun eachFailureIsToldApart() {
        val key = Age.generateIdentity(); val sealed = seal(plain(CHUNK + 1000), key)
        for (check in listOf(false, true)) {
            fun run(file: ByteArray, vararg keys: String) = kind { if (check) Age.checkHeader(ByteArrayInputStream(file), keys.toList()) else Age.decrypt(ByteArrayInputStream(file), ByteArrayOutputStream(), keys.toList()) }
            assertEquals(AgeException.Kind.noMatch, run(sealed, Age.generateIdentity(), classic)); assertEquals("no key in the vault", AgeException.Kind.noMatch, run(sealed))
            for (other in listOf(ByteArray(0), "hello".toByteArray(), ByteArray(100_000), sealed.copyOf(500))) assertEquals(AgeException.Kind.notAge, run(other, key))
            assertEquals(AgeException.Kind.passphrase, run(assets.open("scrypt").use { it.readBytes() }.let { it.copyOfRange(String(it, Charsets.ISO_8859_1).indexOf("\n\n") + 2, it.size) }, key))
            val mac = String(sealed, Charsets.ISO_8859_1).indexOf("\n--- ") + 10
            assertEquals(AgeException.Kind.damaged, run(sealed.copyOf().also { it[mac] = if (it[mac] == 'A'.code.toByte()) 'B'.code.toByte() else 'A'.code.toByte() }, key))
        }
        // Damage in the contents shows only when they are read.
        Age.checkHeader(ByteArrayInputStream(sealed), listOf(key))
        for (bad in listOf(sealed.copyOf(sealed.size - 1), sealed.copyOf(sealed.size - 1016), sealed + 0, sealed.copyOf().also { it[it.size - 1] = (it[it.size - 1] + 1).toByte() }))
            assertEquals(AgeException.Kind.damaged, kind { open(bad, key) })
    }

    /** What the app's own streams throw must come out as it went in: FileCrypt tells a cancelled job from a failed one by it. */
    @Test fun streamFailuresComeBackUnchanged() {
        val key = Age.generateIdentity(); val recipient = Age.recipient(key); val plain = plain(3 * CHUNK + 5); val sealed = seal(plain, key)
        class Failing(private val data: ByteArray, private val at: Int, private val failure: Throwable) : InputStream() {
            private var position = 0
            override fun read(): Int { if (position >= at) throw failure; return data[position++].toInt() and 0xFF }
            override fun read(b: ByteArray, off: Int, len: Int): Int { if (position >= at) throw failure; val n = minOf(len, at - position); System.arraycopy(data, position, b, off, n); position += n; return n }
        }
        class Full(private val room: Int, private val failure: Throwable) : OutputStream() {
            private var size = 0
            override fun write(b: Int) { if (++size > room) throw failure }
            override fun write(b: ByteArray, off: Int, len: Int) { size += len; if (size > room) throw failure }
        }
        for (failure in listOf(IOException("unplugged"), FileCrypt.Cancelled(), IllegalStateException("provider"), SecurityException("revoked"), OutOfMemoryError("test"))) {
            fun same(what: String, body: () -> Unit) = assertSame(what, failure, assertThrows(Throwable::class.java) { body() })
            for (at in listOf(0, 1, CHUNK, plain.size)) same("encrypt, read $at") { Age.encrypt(Failing(plain, at, failure), ByteArrayOutputStream(), recipient) }
            for (at in listOf(0, 100, 5000, CHUNK, sealed.size)) same("decrypt, read $at") { Age.decrypt(Failing(sealed, at, failure), ByteArrayOutputStream(), listOf(key)) }
            same("check") { Age.checkHeader(Failing(sealed, 100, failure), listOf(key)) }
            for (room in listOf(0, CHUNK, 2 * CHUNK + 1)) {
                same("encrypt, write $room") { Age.encrypt(ByteArrayInputStream(plain), Full(room, failure), recipient) }
                same("decrypt, write $room") { Age.decrypt(ByteArrayInputStream(sealed), Full(room, failure), listOf(key)) }
            }
        }
        // And the library still works afterwards.
        assertArrayEquals(plain, open(sealed, key))
    }

    /** A cancelled job must stop at the next part, not at the end of a large file. */
    @Test fun aStoppedJobReadsNoFurther() {
        val key = Age.generateIdentity(); var read = 0
        val endless = object : InputStream() {
            override fun read() = 0
            override fun read(b: ByteArray, off: Int, len: Int): Int { if (read > 10 * CHUNK) throw FileCrypt.Cancelled(); read += len; return len }
        }
        assertThrows(FileCrypt.Cancelled::class.java) { Age.encrypt(endless, ByteArrayOutputStream(), Age.recipient(key)) }
        assertTrue("$read", read <= 12 * CHUNK)
    }

    @Test fun contentsAreWipedFromTheArraysThatCarriedThem() {
        val key = Age.generateIdentity(); val plain = ByteArray(2 * CHUNK + 17) { (it % 251 + 1).toByte() }
        val filled = LinkedHashSet<ByteArray>(); val identity = java.util.Collections.newSetFromMap(java.util.IdentityHashMap<ByteArray, Boolean>())
        val input = object : ByteArrayInputStream(plain) { override fun read(b: ByteArray, off: Int, len: Int): Int { if (identity.add(b)) filled += b; return super.read(b, off, len) } }
        val sealed = ByteArrayOutputStream(); Age.encrypt(input, sealed, Age.recipient(key))
        assertTrue(filled.isNotEmpty()); for (array in filled) assertTrue(array.all { it == 0.toByte() })
        for (fails in listOf(false, true)) {
            val written = ArrayList<ByteArray>()
            val output = object : OutputStream() {
                override fun write(b: Int) = throw AssertionError("byte by byte")
                override fun write(b: ByteArray, off: Int, len: Int) { assertTrue(b.any { it != 0.toByte() }); written += b; if (fails) throw IOException("full") }
            }
            runCatching { Age.decrypt(ByteArrayInputStream(sealed.toByteArray()), output, listOf(key)) }
            assertTrue(written.isNotEmpty()); for (array in written) assertTrue("fails $fails", array.all { it == 0.toByte() })
        }
    }

    /** Each call passes two objects over and back. Leaking them would end the app once Android's limit of 51,200 is reached. */
    @Test fun thousandsOfCallsAndSeveralAtOnce() {
        val key = Age.generateIdentity(); val recipient = Age.recipient(key); val sealed = seal(plain(100), key)
        repeat(30_000) { Age.checkHeader(ByteArrayInputStream(assetClassic), listOf(classic)) }
        val pool = Executors.newFixedThreadPool(6)
        val jobs = List(6) { n -> pool.submit { repeat(50) { i ->
            val plain = plain(CHUNK + n * 1000 + i); val out = ByteArrayOutputStream(); Age.encrypt(ByteArrayInputStream(plain), out, recipient)
            assertArrayEquals(plain, open(out.toByteArray(), key)); assertEquals(AgeException.Kind.noMatch, kind { open(sealed, classic) })
        } } }
        pool.shutdown(); assertTrue(pool.awaitTermination(120, TimeUnit.SECONDS)); jobs.forEach { it.get() }
    }
    private val assetClassic by lazy { assets.open("classic-0.age").use { it.readBytes() } }
}
