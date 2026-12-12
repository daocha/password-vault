package app.passvault

import android.app.Activity
import android.app.Application
import android.os.Bundle
import android.os.SystemClock
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import java.io.File
import java.security.KeyStore
import java.time.Instant

/** Adding and creating file keys through the activity's own code and a real vault, as the buttons on the File encryption screen do. */
class FileKeyImportInstrumentedTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val password = "A lengthy test passphrase 1!"
    private val classic = "AGE-SECRET-KEY-1GFPYYSJZGFPYYSJZGFPYYSJZGFPYYSJZGFPYYSJZGFPYYSJZGFPQ4EGAEX"
    private val otherClassic = "AGE-SECRET-KEY-1EGTZVFFV20835NWYV6270LXYVK2VKNX2MMDKWYKLMGR48UAWX40Q2P2LM0"

    private fun wipe() {
        File(context.noBackupFilesDir, "passvault").deleteRecursively()
        KeyStore.getInstance("AndroidKeyStore").apply { load(null) }.let { ks -> java.util.Collections.list(ks.aliases()).filter { it.startsWith("passvault-") }.forEach(ks::deleteEntry) }
    }
    @Before fun setUp() = wipe()
    @After fun tearDown() = wipe()

    private val windows = object : Application.ActivityLifecycleCallbacks {
        override fun onActivityCreated(activity: Activity, state: Bundle?) { if (activity is MainActivity) { activity.setShowWhenLocked(true); activity.setTurnScreenOn(true) } }
        override fun onActivityStarted(activity: Activity) {}
        override fun onActivityResumed(activity: Activity) {}
        override fun onActivityPaused(activity: Activity) {}
        override fun onActivityStopped(activity: Activity) {}
        override fun onActivitySaveInstanceState(activity: Activity, state: Bundle) {}
        override fun onActivityDestroyed(activity: Activity) {}
    }
    private fun <T> onMain(body: () -> T): T { var value: Result<T>? = null; instrumentation.runOnMainSync { value = runCatching(body) }; return value!!.getOrThrow() }
    private fun get(activity: MainActivity, name: String): Any? = MainActivity::class.java.getDeclaredMethod("get$name").apply { isAccessible = true }.invoke(activity)
    private fun set(activity: MainActivity, name: String, type: Class<*>, value: Any) { MainActivity::class.java.getDeclaredMethod("set$name", type).apply { isAccessible = true }.invoke(activity, value) }
    @Suppress("UNCHECKED_CAST") private fun records(activity: MainActivity) = get(activity, "Records") as List<VaultRecord>
    private fun waitFor(what: String, condition: () -> Boolean) {
        val deadline = SystemClock.uptimeMillis() + 30_000
        while (!onMain(condition) && SystemClock.uptimeMillis() < deadline) Thread.sleep(20)
        assertTrue(what, onMain(condition))
    }

    @Test fun aClassicKeyOpensFilesAndOnlyAPostQuantumKeyEncryptsThem() {
        VaultEngine(ProtectedStorage(context)).apply { create(password); save(listOf(VaultRecord(name = "Bank"))); lock() }
        val app = context.applicationContext as Application; app.registerActivityLifecycleCallbacks(windows)
        var scenario: ActivityScenario<MainActivity>? = null
        try {
            val running = ActivityScenario.launch(MainActivity::class.java); scenario = running
            lateinit var activity: MainActivity; running.onActivity { activity = it }
            waitFor("the vault initializes") { get(activity, "Ready") as Boolean }
            val engine = MainActivity::class.java.getDeclaredField("engine").apply { isAccessible = true }.get(activity) as VaultEngine
            val opened = engine.unlock(password)
            onMain { set(activity, "Records", List::class.java, opened); set(activity, "Unlocked", Boolean::class.javaPrimitiveType!!, true) }
            /** Runs a button's code and waits for its message. */
            fun act(expected: Int, body: () -> Unit) {
                onMain { set(activity, "Message", String::class.java, ""); body() }
                waitFor("message: ${context.getString(expected)}") { !(get(activity, "Busy") as Boolean) && get(activity, "Message") == activity.getString(expected) }
            }
            fun import(secret: String) { MainActivity::class.java.getDeclaredMethod("importFileKey", String::class.java).apply { isAccessible = true }.invoke(activity, secret) }
            fun create() { MainActivity::class.java.getDeclaredMethod("createFileKey").apply { isAccessible = true }.invoke(activity) }

            // A classic key: it opens files, but the vault still has nothing to encrypt to.
            act(R.string.files_key_added_needs_pq) { import(classic) }
            assertEquals(listOf(classic), FileKeys.of(onMain { records(activity) }).map { it.ageIdentity }); assertNull(FileKeys.forEncryption(onMain { records(activity) }))
            act(R.string.files_key_exists) { import("\u0085${classic.lowercase()}\u200B") }

            // A post-quantum key made in the app is the one for new files.
            act(R.string.files_key_created) { create() }
            val current = FileKeys.forEncryption(onMain { records(activity) })!!.ageIdentity!!
            assertTrue(AgeKey.isPostQuantum(current))

            // Another classic key and another post-quantum one only open files: the key for new files stays.
            act(R.string.files_key_added_for_opening) { import(otherClassic) }
            act(R.string.files_key_added_for_opening) { import(Age.generateIdentity()) }
            assertEquals(current, FileKeys.forEncryption(onMain { records(activity) })!!.ageIdentity)

            // The same after locking and unlocking.
            val saved = VaultEngine(ProtectedStorage(context)).unlock(password)
            assertEquals(4, FileKeys.of(saved).size); assertEquals(current, FileKeys.forEncryption(saved)!!.ageIdentity)

            val atLimits = saved.map { key ->
                when (key.ageIdentity) {
                    current -> key.copy(legacy = key.legacy + (FileKeys.CREATED to Instant.MAX.toString()))
                    classic -> key.copy(legacy = key.legacy + (FileKeys.CREATED to Instant.MIN.toString()))
                    else -> key
                }
            }
            val savedWithLimits = engine.save(atLimits)
            onMain { set(activity, "Records", List::class.java, savedWithLimits) }
            act(R.string.files_key_date_out_of_range) { create() }
            val another = Age.generateIdentity()
            act(R.string.files_key_date_out_of_range) { import(another) }
            assertEquals(savedWithLimits, VaultEngine(ProtectedStorage(context)).unlock(password))
        } finally { scenario?.close(); app.unregisterActivityLifecycleCallbacks(windows) }
    }

    @Test fun restoredOffsetStampsChooseTheSameKeyOnTheDeviceRuntime() {
        val current = FileKeys.record("Current", Age.generateIdentity(), "", Instant.parse("2026-01-01T00:00:00Z"))
        val other = FileKeys.record("Restored", Age.generateIdentity(), "")
        val offset = other.copy(legacy = mapOf(FileKeys.CREATED to "2026-01-01t08:00:00.000000001+08:00"))
        assertEquals(Instant.parse("2026-01-01T00:00:00.000000001Z"), FileKeys.created(offset))
        assertEquals(offset, FileKeys.forEncryption(listOf(current, offset)))

        val malformed = other.copy(legacy = mapOf(FileKeys.CREATED to "2030-01-01T๐๐:00:00Z"))
        assertEquals(Instant.EPOCH, FileKeys.created(malformed))
        assertEquals(current, FileKeys.forEncryption(listOf(current, malformed)))
    }

    @Test fun theFirstPostQuantumKeyImportedIsUsedForNewFiles() {
        VaultEngine(ProtectedStorage(context)).apply { create(password); save(listOf(FileKeys.record("Old", classic, ""))); lock() }
        val app = context.applicationContext as Application; app.registerActivityLifecycleCallbacks(windows)
        var scenario: ActivityScenario<MainActivity>? = null
        try {
            val running = ActivityScenario.launch(MainActivity::class.java); scenario = running
            lateinit var activity: MainActivity; running.onActivity { activity = it }
            waitFor("the vault initializes") { get(activity, "Ready") as Boolean }
            val engine = MainActivity::class.java.getDeclaredField("engine").apply { isAccessible = true }.get(activity) as VaultEngine
            val opened = engine.unlock(password); val key = Age.generateIdentity()
            onMain {
                set(activity, "Records", List::class.java, opened); set(activity, "Unlocked", Boolean::class.javaPrimitiveType!!, true); set(activity, "Message", String::class.java, "")
                MainActivity::class.java.getDeclaredMethod("importFileKey", String::class.java).apply { isAccessible = true }.invoke(activity, key)
            }
            waitFor("the key is added") { !(get(activity, "Busy") as Boolean) && get(activity, "Message") == activity.getString(R.string.files_key_added) }
            assertEquals(key, FileKeys.forEncryption(onMain { records(activity) })!!.ageIdentity)
        } finally { scenario?.close(); app.unregisterActivityLifecycleCallbacks(windows) }
    }
}
