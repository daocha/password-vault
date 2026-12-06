# PassVault localization

Every piece of interface text for Android and iOS lives here. The native string resources are generated from it during
the build and are not kept in git:

- Android: Gradle runs `scripts/generate-localizations.py android` before each build and writes the `strings_*.xml`
  files, the system locale configuration and the language picker's table under `android/app/build/`. It reads the
  packaging filters from `locales.json` directly.
- iOS: `xcodegen generate` runs `scripts/generate-localizations.py ios`, which writes the `Localizable.strings` and
  `InfoPlist.strings` files into the `.lproj` folders (git ignores them). Run it yourself before `swift test` or
  `swift run vault-security-checks`, which read those files. It also writes `ios/Sources/VaultCore/AppLanguage.swift`,
  the one generated file kept in git: SwiftPM, and GitHub's code scanning with it, compiles VaultCore straight from the
  repository.

`locales.json` lists the supported language tags and their native names. Keep those tags stable because the apps store
them as preferences. Android keeps Chinese regional qualifiers used by dependency resources. Both platforms bundle the
translations for offline language switching.

`shared/messages.json` defines each message:

- Its ID is the Android resource name (`main_cancel`). Text that only iOS has gets an `ios_` ID (`ios_app_version`).
- `androidFile` is the Android `strings_*.xml` file it goes in. Text that only iOS has has none.
- `appleKeys` maps iOS tables to the lookup keys the Swift code uses. The tables are `PassVault` and `AutoFill`
  (`Localizable.strings`) and `PassVault/InfoPlist` and `AutoFill/InfoPlist` (permission prompts). A table can list
  several keys for one message, such as `Length: %1$lld` and `Length: %lld`. Text that only Android has has none.
- `arguments` lists the placeholder types in order: `integer` or `text`.

A message goes only to the platforms it names, so the catalog holds the text of both apps.

Each language has a file in `shared/` with the text of every message. Placeholders are numbered (`{0}`, `{1}`), and
translators can reorder them; the generator writes each platform's format specifiers. The Android text is the reference.
Where iOS words a message differently, the language file has an override for that iOS table. Removing the override makes
iOS use the Android wording.

`glossary.json` fixes how each language translates the app's own terms. `terms` maps an English term to the words a
translation of any text containing it must use (`"decoy vault": "デコイ保管庫"`); `avoid` lists words that mistranslate
a term in that language, such as a word for radio frequency where the text means how often. Add an entry when a review
finds a term translated two ways or wrongly, so the build keeps it fixed.

The English permission prompts are `INFOPLIST_KEY_` settings in `ios/project.yml`; the generator checks that they match
`en.json`.

`python3 scripts/generate-localizations.py check` validates the catalog without writing anything: missing translations,
glossary terms, mismatched placeholders, an out-of-date `AppLanguage.swift`, and string resources kept in the source
tree. Both CI workflows run it. Android CI also checks every supported locale in the assembled APK, and the iOS
simulator checks the app and AutoFill bundles.
