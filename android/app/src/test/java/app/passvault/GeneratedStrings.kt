package app.passvault

import java.io.File

/** A string resource file generated from localization/; Gradle passes its folder (GenerateLocalizations in build.gradle.kts). */
internal fun generatedStrings(folder: String, file: String = "strings_main.xml") =
    File(checkNotNull(System.getProperty("passvault.generatedRes")) { "Run the unit tests through Gradle" }, "$folder/$file")
