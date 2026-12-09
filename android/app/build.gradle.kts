import com.android.build.api.artifact.SingleArtifact
import com.android.build.api.variant.BuiltArtifactsLoader
import groovy.json.JsonSlurper
import java.security.MessageDigest
import java.security.SecureRandom
import javax.inject.Inject
import org.gradle.process.CommandLineArgumentProvider
import org.gradle.process.ExecOperations

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}
// Debug builds can update from a server on your LAN (scripts/serve-dev-update.sh). The host comes from the
// gitignored .env at the repository root (or the environment), so no address is ever committed.
val dotEnv = providers.fileContents(layout.projectDirectory.file("../../.env")).asText.orNull.orEmpty()
    .lineSequence().map(String::trim).filter { it.isNotEmpty() && !it.startsWith("#") && "=" in it }
    .associate { line -> line.substringBefore("=").removePrefix("export ").trim() to line.substringAfter("=").substringBefore(" #").trim().trim('"', '\'') }
fun devSetting(name: String) = providers.environmentVariable(name).orNull ?: dotEnv[name]
val devUpdateHost = devSetting("PASSVAULT_DEV_UPDATE_HOST")?.takeIf(String::isNotBlank)?.also {
    require(Regex("^[A-Za-z0-9.-]+$").matches(it)) { "PASSVAULT_DEV_UPDATE_HOST must be an IPv4 address or host name" }
}
val devUpdatePort = (devSetting("PASSVAULT_DEV_UPDATE_PORT") ?: "8766").also {
    require(it.toIntOrNull() in 1..65535) { "PASSVAULT_DEV_UPDATE_PORT must be a port number" }
}
// scripts/serve-dev-update.sh answers only under this path, so others on the LAN cannot find or download the debug APK.
// Made once and kept next to the debug key, which these updates need anyway, so it stays the same across builds and clones.
val devUpdateSecret = devUpdateHost?.let {
    val file = File(System.getProperty("user.home"), ".android/passvault-dev-update-secret")
    if (!file.isFile) {
        file.parentFile.mkdirs()
        val bytes = ByteArray(16).also { random -> SecureRandom().nextBytes(random) }
        file.createNewFile()
        file.setReadable(false, false); file.setWritable(false, false)
        file.setReadable(true, true); file.setWritable(true, true)
        file.writeText(bytes.joinToString("") { byte -> "%02x".format(byte) } + "\n")
    }
    file.readText().trim().also { secret ->
        require(Regex("[0-9a-f]{32}").matches(secret)) { "$file must hold a 32-digit hex secret; delete it to make a new one" }
    }
}
// The official age library (filippo.io/age), built from agelib/ by Go's own tool. Needs Go and the NDK; see agelib/build-android.sh.
val ageLibrary = tasks.register<BuildAgeLibrary>("buildAgeLibrary") {
    group = "build"; description = "Builds the age library for Android with gomobile."
    sources.from(listOf("agelib.go", "go.mod", "go.sum", "build-android.sh").map { rootProject.layout.projectDirectory.file("../agelib/$it") })
    aar.set(layout.buildDirectory.file("agelib/agelib.aar"))
    sdk.set(androidComponents.sdkComponents.sdkDirectory.map { it.asFile.path })
}
// Interface text lives in localization/ (see its README). Each build generates the string resources from it.
val localization = rootProject.layout.projectDirectory.dir("../localization")
android {
    namespace = "app.passvault"
    compileSdk = 36
    defaultConfig {
        applicationId = "app.passvault.mobile"
        minSdk = 30
        targetSdk = 36
        versionCode = 16
        versionName = "2026.12.02"
        manifestPlaceholders["appLabel"] = "PassVault"
        buildConfigField("String", "DEV_UPDATE_URL", "\"\"")
    }
    // Instrumented tests run on an emulator, which has no hardware-backed keys, so they use the emulator-only "qa" variant.
    testBuildType = "qa"
    defaultConfig.testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    buildFeatures { compose = true; buildConfig = true }
    // Only the app's own languages (localization/locales.json). Libraries ship ~80 translations each; the Chinese forms they use
    // (zh-rCN/TW/HK) are kept so system pieces such as the date picker and the biometric prompt stay translated.
    androidResources {
        val locales = JsonSlurper().parseText(localization.file("locales.json").let(providers::fileContents).asText.get()) as Map<*, *>
        localeFilters += (locales["languages"] as List<*>).map { language ->
            language as Map<*, *>
            (language["androidQualifier"] ?: language["tag"]).toString().ifEmpty { language["tag"].toString() }
        } + (locales["androidLibraryLocales"] as List<*>).map(Any?::toString)
    }
    // The language is chosen inside the app, so every Play install needs every translation. With language splits, Play
    // installs only the phone's own languages, and choosing Chinese on a phone set to English would show English.
    bundle { language { enableSplit = false } }
    // Code and native libraries are stored compressed: about half the APK download, unpacked once at install.
    packaging {
        jniLibs { useLegacyPackaging = true }; dex { useLegacyPackaging = true }
        // BouncyCastle's data files (post-quantum tables, X.509 messages); the KeePass import uses only Argon2, ChaCha20 and Salsa20.
        resources { excludes += "org/bouncycastle/**" }
    }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    // Release builds come out unsigned: Gradle runs third-party code, so scripts/_signing-common.sh signs them after it exits.
    buildTypes {
        // UPDATE_CHANNEL: "none" (qa, and debug without a LAN server: no update check), "lan" (debug with
        // PASSVAULT_DEV_UPDATE_HOST), "github" (sideload APK), "play" (Google Play AAB).
        // REQUIRE_UNLOCKED_DEVICE: Keystore keys refuse to work while the phone is locked. Only qa (emulator tests) leaves it off: CI
        // emulators cannot be unlocked reliably, and the tests only need a secure lock screen to exist.
        all { buildConfigField("boolean", "ALLOW_SOFTWARE_KEYSTORE", "false"); buildConfigField("boolean", "REQUIRE_UNLOCKED_DEVICE", "true"); buildConfigField("String", "UPDATE_CHANNEL", "\"none\"") }
        // Own package name and label so the debug build installs next to (not over) a release build signed with a different key.
        debug {
            applicationIdSuffix = ".debug"; versionNameSuffix = "-debug"; manifestPlaceholders["appLabel"] = "PassVault Dev"
            if (devUpdateHost != null) {
                buildConfigField("String", "UPDATE_CHANNEL", "\"lan\"")
                buildConfigField("String", "DEV_UPDATE_URL", "\"http://$devUpdateHost:$devUpdatePort/$devUpdateSecret/\"")
            }
        }
        release {
            isMinifyEnabled = true; isShrinkResources = true; proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // Phones are ARM; x86 is only for emulators, which use the debug and qa builds (they keep every ABI).
            ndk { abiFilters += listOf("arm64-v8a", "armeabi-v7a") }
            buildConfigField("String", "UPDATE_CHANNEL", "\"github\"")
        }
        // Upload this variant to Play. It updates through Play and has no INTERNET or APK-install permission.
        create("playRelease") { initWith(getByName("release")); matchingFallbacks += listOf("release"); buildConfigField("String", "UPDATE_CHANNEL", "\"play\"") }
        // Emulator-only build: emulators lack hardware-backed keys. Never distribute this variant.
        create("qa") { initWith(getByName("debug")); applicationIdSuffix = ".qa"; versionNameSuffix = "-qa"; manifestPlaceholders["appLabel"] = "PassVault QA"; buildConfigField("boolean", "ALLOW_SOFTWARE_KEYSTORE", "true")
            buildConfigField("boolean", "REQUIRE_UNLOCKED_DEVICE", "false"); buildConfigField("String", "UPDATE_CHANNEL", "\"none\""); buildConfigField("String", "DEV_UPDATE_URL", "\"\"") }
    }
    // Instrumented tests open transfers written by the iOS app (fixtures/transfer) and age files (fixtures/age.md).
    sourceSets.getByName("androidTest") { assets.srcDirs("../../fixtures/transfer", "../../fixtures/age-testkit", "../../fixtures/age-before-go", "../../fixtures/age-spec") }
    // Network, install permission and FileProvider exist in debug only when a LAN update server is set.
    if (devUpdateHost != null) sourceSets.getByName("debug") {
        manifest.srcFile("src/lanUpdate/AndroidManifest.xml")
        res.srcDir("src/lanUpdate/res")
    }
}
androidComponents.onVariants { variant ->
    val strings = tasks.register<GenerateLocalizations>("${variant.name}GenerateLocalizations") {
        script.set(rootProject.layout.projectDirectory.file("../scripts/generate-localizations.py"))
        catalog.set(localization)
        // The generator checks the English iOS permission prompts against it.
        iosProject.set(rootProject.layout.projectDirectory.file("../ios/project.yml"))
    }
    variant.sources.res?.addGeneratedSourceDirectory(strings, GenerateLocalizations::resDir)
    // A Java source folder: the Kotlin plugin compiles .kt files there, but not generated folders added as Kotlin sources.
    variant.sources.java?.addGeneratedSourceDirectory(strings, GenerateLocalizations::kotlinDir)
    // Unit tests read the generated resources.
    tasks.matching { it.name == "test${variant.name.replaceFirstChar(Char::uppercase)}UnitTest" }.configureEach {
        (this as Test).jvmArgumentProviders.add(GeneratedStringsFolder(strings.flatMap { it.resDir }))
    }
}
androidComponents.onVariants(androidComponents.selector().withBuildType("debug")) { variant ->
    // Every debug build, with or without a LAN server, must count as newer than the installed one: seconds since 2026-01-01 UTC
    // (earlier LAN builds counted minutes, which are far smaller, so they still upgrade; two builds a minute apart no longer collide).
    val stamp = (System.currentTimeMillis() / 1000 - 1_767_225_600).toInt()
    variant.outputs.forEach { it.versionCode.set(stamp) }
    if (devUpdateHost == null) return@onVariants
    val network = tasks.register<LanNetworkConfig>("${variant.name}LanNetworkConfig") { host.set(devUpdateHost) }
    variant.sources.res?.addGeneratedSourceDirectory(network, LanNetworkConfig::outputDir)
    val publish = tasks.register<PublishLanUpdate>("${variant.name}PublishLanUpdate") {
        apkFolder.set(variant.artifacts.get(SingleArtifact.APK))
        loader.set(variant.artifacts.getBuiltArtifactsLoader())
        outputDir.set(rootProject.layout.projectDirectory.dir("dist/dev-update"))
    }
    tasks.matching { it.name == "assemble${variant.name.replaceFirstChar(Char::uppercase)}" }.configureEach { finalizedBy(publish) }
}

/** Writes the string resources, system locale list and language table from localization/ with scripts/generate-localizations.py. */
abstract class GenerateLocalizations @Inject constructor(private val exec: ExecOperations) : DefaultTask() {
    @get:InputFile @get:PathSensitive(PathSensitivity.RELATIVE) abstract val script: RegularFileProperty
    @get:InputDirectory @get:PathSensitive(PathSensitivity.RELATIVE) abstract val catalog: DirectoryProperty
    @get:InputFile @get:PathSensitive(PathSensitivity.RELATIVE) abstract val iosProject: RegularFileProperty
    @get:OutputDirectory abstract val resDir: DirectoryProperty
    @get:OutputDirectory abstract val kotlinDir: DirectoryProperty
    @TaskAction fun generate() {
        // Only this task writes these folders: start empty so a removed language or file leaves nothing behind.
        val folders = listOf(resDir, kotlinDir).map { it.get().asFile.apply { deleteRecursively(); mkdirs() } }
        exec.exec { commandLine("python3", script.get().asFile.path, "android", "--res", folders[0].path, "--kotlin", folders[1].path) }
    }
}

/** Passes unit tests the generated string resources' folder, which also makes it an input of the test task. */
class GeneratedStringsFolder(
    @get:InputDirectory @get:PathSensitive(PathSensitivity.RELATIVE) val folder: Provider<Directory>,
) : CommandLineArgumentProvider {
    override fun asArguments() = listOf("-Dpassvault.generatedRes=${folder.get().asFile.path}")
}

/** Runs agelib/build-android.sh when the Go code, its pinned versions or the script changed. */
abstract class BuildAgeLibrary : DefaultTask() {
    @get:InputFiles @get:PathSensitive(PathSensitivity.NAME_ONLY) abstract val sources: ConfigurableFileCollection
    @get:OutputFile abstract val aar: RegularFileProperty
    @get:Internal abstract val sdk: Property<String>
    @get:Inject abstract val exec: ExecOperations
    @TaskAction fun build() {
        exec.exec {
            commandLine(sources.files.single { it.name == "build-android.sh" }.path, aar.get().asFile.path)
            environment("ANDROID_HOME", sdk.get()); environment("JAVA_HOME", System.getProperty("java.home"))
        }
    }
}

/** Lets the debug app use plain HTTP to the LAN update host and nowhere else. */
abstract class LanNetworkConfig : DefaultTask() {
    @get:Input abstract val host: Property<String>
    @get:OutputDirectory abstract val outputDir: DirectoryProperty
    @TaskAction fun write() {
        outputDir.get().file("xml/lan_update_network.xml").asFile.apply { parentFile.mkdirs() }.writeText("""
            <network-security-config>
                <domain-config cleartextTrafficPermitted="true"><domain includeSubdomains="false">${host.get()}</domain></domain-config>
            </network-security-config>
        """.trimIndent())
    }
}

/** Copies the debug APK to android/dist/dev-update with the latest.json and SHA256SUMS that the app reads. */
abstract class PublishLanUpdate : DefaultTask() {
    @get:InputFiles abstract val apkFolder: DirectoryProperty
    @get:Internal abstract val loader: Property<BuiltArtifactsLoader>
    @get:OutputDirectory abstract val outputDir: DirectoryProperty
    @TaskAction fun publish() {
        val built = loader.get().load(apkFolder.get()) ?: throw GradleException("No debug APK was built")
        val output = built.elements.single()
        val code = output.versionCode ?: throw GradleException("The debug APK has no version code")
        val directory = outputDir.get().asFile.apply { mkdirs() }
        val name = "PassVault-debug-$code.apk"
        val apk = File(output.outputFile).copyTo(File(directory, name), overwrite = true)
        val sha = MessageDigest.getInstance("SHA-256").digest(apk.readBytes()).joinToString("") { "%02x".format(it) }
        File(directory, "PassVault-debug-$code.SHA256SUMS").writeText("$sha  $name\n")
        val json = """{"versionCode":$code,"versionName":"${output.versionName.orEmpty()}","apk":"$name","size":${apk.length()}}"""
        File(directory, "latest.json.part").apply { writeText(json + "\n") }.renameTo(File(directory, "latest.json"))
        // Only now drop older builds, so latest.json never names a file that is missing.
        directory.listFiles()?.filter { it.name.startsWith("PassVault-debug-") && !it.name.startsWith("PassVault-debug-$code.") }
            ?.forEach { it.delete() }
        logger.lifecycle("LAN update: android/dist/dev-update/$name (versionCode $code)")
    }
}

kotlin { compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) } }
dependencies {
    implementation(platform("androidx.compose:compose-bom:2025.12.00"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.activity:activity-compose:1.12.1")
    implementation("androidx.fragment:fragment-ktx:1.8.9")
    implementation("androidx.biometric:biometric:1.1.0")
    implementation("com.goterl:lazysodium-android:5.2.0@aar")
    implementation("net.java.dev.jna:jna:5.17.0@aar")
    // Authenticator QR scanning: on-device camera preview and decoding only (no Play services, no network).
    implementation("androidx.camera:camera-camera2:1.4.2")
    implementation("androidx.camera:camera-lifecycle:1.4.2")
    implementation("androidx.camera:camera-view:1.4.2")
    implementation("com.google.zxing:core:3.5.3")
    // Encrypting files (age). Only Age.kt uses it.
    implementation(files(ageLibrary.flatMap { it.aar }))
    // KeePass (.kdbx) import: Argon2d/Argon2id, ChaCha20 and Salsa20 (libsodium has Argon2id only). R8 keeps only the classes used.
    implementation("org.bouncycastle:bcprov-jdk18on:1.87")
    // In-app updates: Google Play's update flow for Play installs (talks to the Play Store app, not the network).
    implementation("com.google.android.play:app-update:2.1.0")
    // App password guessability (zxcvbn): dictionaries, keyboard patterns, dates and l33t, all bundled in the jar; nothing is sent anywhere.
    implementation("com.nulab-inc:zxcvbn:1.9.0")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20250517")
    androidTestImplementation("androidx.test:runner:1.6.2")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
    androidTestImplementation(platform("androidx.compose:compose-bom:2025.12.00"))
    androidTestImplementation("androidx.compose.ui:ui-test-junit4")
    // The empty activity Compose tests host their content in; only in the emulator-only qa build, never in a release.
    "qaImplementation"("androidx.compose.ui:ui-test-manifest")
    androidTestImplementation("org.json:json:20250517")
}
