package app.passvault

import org.junit.Assert.*
import org.junit.Test
import java.io.File

class AgeKeyTest {
    private val classic = "AGE-SECRET-KEY-1GFPYYSJZGFPYYSJZGFPYYSJZGFPYYSJZGFPYYSJZGFPYYSJZGFPQ4EGAEX" // from the age specification
    private val postQuantum = File("../../fixtures/age-spec/hybrid-key.txt").readLines().first()

    @Test fun recognisesBothTypesOfKey() {
        for (key in listOf(classic, postQuantum) + List(8) { TestAgeKeys.postQuantum() }) for (text in listOf(key, key.lowercase(), " $key\n", "\u001C\u0085$key\u200B")) {
            assertTrue(text, AgeKey.isIdentity(text)); assertEquals(text, key != classic, AgeKey.isPostQuantum(text))
        }
    }

    @Test fun refusesEverythingElse() {
        val recipient = File("../../fixtures/age-spec/hybrid-key.txt").readLines()[1]
        for (bad in listOf("", "1", "AGE-SECRET-KEY-1", "AGE-SECRET-KEY-PQ-1", "not a key", recipient, "age1zvkyg2lqzraa2lnjvqej32nkuu0ues2s82hzrye869xeexvn73equnujwj", "$classic\n$postQuantum", "$classic $classic", classic.substring(0, 20) + "\u0085" + classic.substring(20))) {
            assertFalse(bad, AgeKey.isIdentity(bad)); assertFalse(bad, AgeKey.isPostQuantum(bad))
        }
        for (key in listOf(classic, postQuantum)) {
            // A mistyped, missing, doubled or swapped character: the checksum catches each of them, anywhere in the key.
            for (i in key.indices) {
                assertFalse(AgeKey.isIdentity(key.replaceRange(i, i + 1, if (key[i] == 'Q') "P" else "Q"))); assertFalse(AgeKey.isIdentity(key.removeRange(i, i + 1)))
                assertFalse(AgeKey.isIdentity(key.replaceRange(i, i, "Q")))
                if (i > 0 && key[i] != key[i - 1]) assertFalse(AgeKey.isIdentity(key.replaceRange(i - 1, i + 1, "${key[i]}${key[i - 1]}")))
            }
            assertFalse("mixed case", AgeKey.isIdentity(key.replaceFirst("SECRET", "secret")))
            // The right checksum for the other type of key must not do.
            assertFalse(AgeKey.isIdentity(if (key == classic) key.replace("KEY-1", "KEY-PQ-1") else key.replace("KEY-PQ-1", "KEY-1")))
        }
        // The Kelvin sign is a k in lower case, but the age library would refuse the key, and with it every other key it is given.
        val kelvin = postQuantum.replaceFirst("KEY", 0x212A.toChar() + "EY"); assertEquals(postQuantum.lowercase(), kelvin.lowercase()); assertFalse(AgeKey.isIdentity(kelvin))
    }
}
