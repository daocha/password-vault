package app.passvault

import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import java.time.Instant

/** Settings › File encryption on its own: which key it encrypts to, and what it offers when the vault has only classic keys. */
class FileEncryptionScreenInstrumentedTest {
    @get:Rule val rule = createComposeRule()
    private val context get() = InstrumentationRegistry.getInstrumentation().targetContext
    private fun text(id: Int, vararg arguments: Any) = context.getString(id, *arguments)
    private val classic = FileKeys.record("Old archive key", "AGE-SECRET-KEY-1GFPYYSJZGFPYYSJZGFPYYSJZGFPYYSJZGFPYYSJZGFPYYSJZGFPQ4EGAEX", "", Instant.parse("2026-06-01T00:00:00Z"))
    private val postQuantum = FileKeys.record("My key", Age.generateIdentity().encoded, "", Instant.parse("2026-01-01T00:00:00Z"))
    private var created = 0; private var encrypts = 0; private var decrypts = 0; private var copied: String? = null

    private fun show(keys: List<VaultRecord>, working: Boolean = false) = rule.setContent {
        FileEncryptionScreen(FileKeys.of(keys), backupNeeded = false, onBack = {}, onCreateKey = { created++ }, onImportKey = {}, working = working,
            onEncrypt = { encrypts++ }, onDecrypt = { decrypts++ }, onCopyPublic = { copied = it }, onSharePublic = {}, onOpenKey = {}, onBackup = {})
    }
    /** Buttons with an icon have two spaces before their text. */
    private fun button(id: Int) = rule.onNodeWithText("  " + text(id))
    private fun shown(id: Int) = rule.onNodeWithText(text(id))

    @Test fun classicKeysOnlyOpenFilesAndTheScreenAsksForAPostQuantumKey() {
        show(listOf(classic))
        button(R.string.files_encrypt).assertIsNotEnabled()
        button(R.string.files_decrypt).assertIsEnabled().performScrollTo().performClick()
        rule.runOnIdle { assertEquals(1, decrypts); assertEquals(0, encrypts) }
        shown(R.string.files_pq_needed_title).assertExists(); shown(R.string.files_pq_needed_body).assertExists(); shown(R.string.files_classic_note).assertExists()
        // No public key to hand out: a file encrypted to the classic one would be made with a classic key all the same.
        shown(R.string.files_public_key).assertDoesNotExist(); button(R.string.files_copy).assertDoesNotExist(); button(R.string.files_share).assertDoesNotExist()
        // Listed for what it is, and not as the key for new files.
        shown(R.string.files_key_x25519).assertExists()
        rule.onNodeWithText(text(R.string.files_key_current, text(R.string.files_key_x25519))).assertDoesNotExist()
    }

    @Test fun creatingTheFirstPostQuantumKeyWarnsAboutLosingIt() {
        show(listOf(classic))
        shown(R.string.files_create_key).performScrollTo().performClick()
        // The wording for a first key, with the loss warning, not the one about replacing the current key.
        shown(R.string.files_create_body).assertExists(); shown(R.string.files_create_another_body).assertDoesNotExist()
        shown(R.string.files_create_action).assertIsNotEnabled()
        rule.onNode(isToggleable()).performClick()
        shown(R.string.files_create_action).assertIsEnabled().performClick()
        rule.runOnIdle { assertEquals(1, created) }
    }

    @Test fun thePostQuantumKeyIsUsedEvenWhenAClassicOneIsNewer() {
        show(listOf(classic, postQuantum))
        button(R.string.files_encrypt).assertIsEnabled().performScrollTo().performClick()
        rule.runOnIdle { assertEquals(1, encrypts) }
        rule.onNodeWithText(text(R.string.files_key_current, text(R.string.files_key_pq))).assertExists()
        shown(R.string.files_key_x25519).assertExists(); shown(R.string.files_classic_note).assertExists(); shown(R.string.files_pq_needed_title).assertDoesNotExist()
        // The public key handed out is the post-quantum one.
        val recipient = Age.parseIdentity(postQuantum.ageIdentity!!).recipient.encoded
        rule.waitUntil(10_000) { runCatching { button(R.string.files_copy).assertIsEnabled() }.isSuccess }
        button(R.string.files_copy).performScrollTo().performClick()
        rule.runOnIdle { assertEquals(recipient, copied); assertTrue(recipient.startsWith("age1pq1")) }
    }

    @Test fun withOnlyPostQuantumKeysNothingIsSaidAboutClassicOnes() {
        show(listOf(postQuantum))
        button(R.string.files_encrypt).assertIsEnabled()
        shown(R.string.files_classic_note).assertDoesNotExist(); shown(R.string.files_pq_needed_title).assertDoesNotExist(); shown(R.string.files_public_key).assertExists()
    }

    @Test fun bothButtonsWaitForARunningFile() {
        show(listOf(classic, postQuantum), working = true)
        button(R.string.files_encrypt).assertIsNotEnabled(); button(R.string.files_decrypt).assertIsNotEnabled()
    }

    @Test fun anEmptyVaultOffersToCreateOrAddAKey() {
        show(emptyList())
        shown(R.string.files_no_key_title).assertExists(); shown(R.string.files_create_key).assertExists(); shown(R.string.files_import_key).assertExists()
        shown(R.string.files_pq_needed_title).assertDoesNotExist(); button(R.string.files_encrypt).assertDoesNotExist()
    }
}
