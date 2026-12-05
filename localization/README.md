# PassVault localization

`locales.json` lists the supported language tags and their native names. Keep those tags stable because the apps store them as preferences. The generator writes the language pickers, the Android system locale configuration and packaging filters, and the Swift language enum. Android keeps Chinese regional qualifiers used by dependency resources. Both platforms bundle the translations for offline language switching.

`shared/messages.json` maps stable message IDs to Android resources and the iOS app or AutoFill keys. Each language has a file in `shared/` with the message text. Localized values use numbered placeholders such as `{0}`, and each message declares their types in argument order. Translators can reorder them. The generator writes the corresponding native format specifiers. A locale can specify a target override when it needs distinct wording.

Edit platform-specific text outside the marked generated sections of the native resource files. This includes Android file encryption and update screens, iOS permission descriptions, and the app version label. When moving a message into the catalog, retain its existing lookup keys and remove the old entries from the editable parts of the native files.

From the repository root, run `python3 scripts/generate-localizations.py` and commit the generated files with your edits. Both CI workflows run the same command with `--check` to catch stale files, missing resources and format errors. Android CI checks the assembled APK for all advertised languages. The iOS simulator checks the app and AutoFill bundles.
