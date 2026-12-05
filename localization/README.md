# PassVault localization

Every piece of interface text for Android and iOS lives here. The Android `strings_*.xml` files and the iOS
`Localizable.strings` and `InfoPlist.strings` files are generated from it: don't edit them by hand.

`locales.json` lists the supported language tags and their native names. Keep those tags stable because the apps store them
as preferences. The generator writes the language pickers, the Android system locale configuration and packaging filters,
and the Swift language enum. Android keeps Chinese regional qualifiers used by dependency resources. Both platforms bundle
the translations for offline language switching.

`shared/messages.json` defines each message:

- Its ID is the Android resource name (`main_cancel`). Text that only iOS has gets an `ios_` ID (`ios_app_version`).
- `androidFile` is the Android `strings_*.xml` file it goes in. Text that only iOS has has none.
- `appleKeys` maps iOS tables to the lookup keys the Swift code uses. The tables are `PassVault` and `AutoFill`
  (`Localizable.strings`) and `PassVault/InfoPlist` and `AutoFill/InfoPlist` (permission prompts). A table can list
  several keys for one message, such as `Length: %1$lld` and `Length: %lld`. Text that only Android has has none.
- `arguments` lists the placeholder types in order: `integer` or `text`.

Each language has a file in `shared/` with the text of every message. Placeholders are numbered (`{0}`, `{1}`), and
translators can reorder them; the generator writes each platform's format specifiers. The Android text is the reference.
Where iOS words a message differently, the language file has an override for that iOS table. Removing the override makes iOS
use the Android wording.

The English permission prompts are `INFOPLIST_KEY_` settings in `ios/project.yml`; the generator checks that they match
`en.json`.

From the repository root, run `python3 scripts/generate-localizations.py` and commit the generated files with your edits.
Both CI workflows run the same command with `--check` to catch stale or hand-written files, missing translations and format
errors. Android CI checks the assembled APK for all advertised languages. The iOS simulator checks the app and AutoFill
bundles.
