package app.passvault

import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import java.time.LocalDate
import java.time.ZoneOffset
import java.util.Locale

/** Dates follow the app's language, not the system locale: the text around them is in the app's language. */
class DateFormatTest {
    private lateinit var system: Locale
    @Before fun englishSystem() { system = Locale.getDefault(); Locale.setDefault(Locale.US) }
    @After fun restore() { Locale.setDefault(system) }

    private val date = LocalDate.of(2026, 12, 6)
    private val instant = "2026-12-06T09:30:00Z"

    @Test fun formatDateUsesTheGivenLocaleNotTheSystemOne() {
        val english = formatDate(date, Locale.US)
        assertEquals("06.12.2026", formatDate(date, Locale.GERMAN))
        assertEquals("2026/12/06", formatDate(date, Locale.JAPANESE))
        assertNotEquals(english, formatDate(date, Locale.FRENCH))
        assertTrue(english, english.contains("Dec"))
    }

    @Test fun formatUpdatedUsesTheGivenLocaleNotTheSystemOne() {
        val german = formatUpdated(instant, Locale.GERMAN, ZoneOffset.UTC)!!
        val english = formatUpdated(instant, Locale.US, ZoneOffset.UTC)!!
        assertTrue(german, german.startsWith("06.12.2026") && german.contains("09:30"))
        assertTrue(english, english.contains("Dec") && english.contains("9:30"))
        assertNull("not a timestamp", formatUpdated("not a date", Locale.GERMAN))
    }

    @Test fun formatEpochUsesTheGivenLocale() {
        val seconds = java.time.Instant.parse(instant).epochSecond
        assertEquals(formatUpdated(instant, Locale.KOREAN), formatEpoch(seconds, Locale.KOREAN))
        assertNotEquals(formatEpoch(seconds, Locale.US), formatEpoch(seconds, Locale.KOREAN))
    }
}
