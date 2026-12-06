package app.passvault

import android.app.Notification
import android.content.Context
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test

/**
 * The AutoFill suggestion and the clipboard notification are in PassVault's language, like the screens that quote them. A service
 * gets the system's locale, so they used to stay in the phone's language.
 */
class ServiceLanguageInstrumentedTest {
    @Test fun servicesShowPassVaultsLanguageNotTheSystems() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val settings = context.getSharedPreferences("settings", Context.MODE_PRIVATE)
        val saved = settings.getString("language", null)
        try {
            val tag = if (context.resources.configuration.locales[0].language == "ja") "de" else "ja"
            settings.edit().putString("language", tag).commit()
            val chosen = context.createConfigurationContext(languageConfiguration(context.resources.configuration, tag))
            assertEquals(chosen.getString(R.string.autofill_unlock), PassVaultAutofillService.unlockLabel(context))
            assertNotEquals(context.getString(R.string.autofill_unlock), PassVaultAutofillService.unlockLabel(context))
            val notification = ClipboardClearService.notification(context, 60_000)
            assertEquals(chosen.getString(R.string.seed_notif_title), notification.extras.getString(Notification.EXTRA_TITLE))
            assertEquals(chosen.getString(R.string.seed_notif_text), notification.extras.getString(Notification.EXTRA_TEXT))
            assertEquals(chosen.getString(R.string.seed_notif_clear), notification.actions.single().title.toString())

            // A language change applies to the next suggestion: the service looks the language up on every request.
            settings.edit().putString("language", "").commit()
            assertEquals(context.getString(R.string.autofill_unlock), PassVaultAutofillService.unlockLabel(context))
        } finally {
            settings.edit().apply { if (saved == null) remove("language") else putString("language", saved) }.commit()
        }
    }
}
