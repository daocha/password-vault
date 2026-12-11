package app.passvault

/**
 * Recognises age secret keys by their standard encoding, Bech32 (BIP 173) of 32 bytes, checksum included. Every vault is searched for
 * keys when it opens, so this is plain Kotlin: a vault must open even where the native library behind [Age] does not load. Anything done
 * with a key is up to [Age]. The iOS app recognises keys the same way.
 */
object AgeKey {
    private const val CLASSIC = "age-secret-key-"; private const val POST_QUANTUM = "age-secret-key-pq-"
    /** Whether [text] is an `AGE-SECRET-KEY-1…` or `AGE-SECRET-KEY-PQ-1…` key. */
    fun isIdentity(text: String) = prefix(text) != null
    /** Whether [text] is a post-quantum key (`AGE-SECRET-KEY-PQ-1…`). */
    fun isPostQuantum(text: String) = prefix(text) == POST_QUANTUM

    /** Match iOS, keeping surrounding whitespace previously accepted by either app. Never trim inside a key. */
    fun trim(text: String): String = text.trim { it in '\t'..'\r' || it in '\u001C'..' ' ||
        it == '\u0085' || it == '\u00A0' || it == '\u1680' || it in '\u2000'..'\u200B' ||
        it == '\u2028' || it == '\u2029' || it == '\u202F' || it == '\u205F' || it == '\u3000' }

    private const val CHARSET = "qpzry9x8gf2tvdw0s3jn54khce6mua7l"
    private val GENERATOR = intArrayOf(0x3b6a57b2, 0x26508e6d, 0x1ea119fa, 0x3d4233dd, 0x2a1462b3)
    /** The key's prefix in lower case, or null when [text] is not a key. */
    private fun prefix(text: String): String? {
        val key = trim(text); val lower = key.lowercase()
        // Some other characters turn into ASCII letters in lower case (the Kelvin sign into k).
        if (key.any { it.code > 0x7F }) return null
        if (key != lower && key != key.uppercase()) return null
        val prefix = lower.substringBeforeLast('1', "")
        if (prefix != CLASSIC && prefix != POST_QUANTUM) return null
        val values = lower.substring(prefix.length + 1).map { CHARSET.indexOf(it) }
        // 32 bytes are 52 characters of 5 bits, the last 4 bits of which are zero, then 6 characters of checksum.
        if (values.size != 58 || values.any { it < 0 } || values[51] and 0xF != 0) return null
        var check = 1
        for (value in prefix.map { it.code shr 5 } + 0 + prefix.map { it.code and 31 } + values) {
            val top = check ushr 25; check = ((check and 0x1ffffff) shl 5) xor value
            for (i in GENERATOR.indices) if ((top ushr i) and 1 == 1) check = check xor GENERATOR[i]
        }
        return prefix.takeIf { check == 1 }
    }
}
