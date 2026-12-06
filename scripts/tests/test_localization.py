import io
import json
import runpy
import subprocess
import tempfile
import unittest
from contextlib import contextmanager, redirect_stderr, redirect_stdout
from pathlib import Path


SCRIPT = Path(__file__).resolve().parents[1] / "generate-localizations.py"
GENERATOR = runpy.run_path(str(SCRIPT))
# run_path returns a copy of the module's globals; the functions read the originals.
MODULE = GENERATOR["main"].__globals__
render = GENERATOR["native_message"]
LANGUAGES = [
    {"tag": "en", "name": "English", "swiftCase": "english", "androidQualifier": ""},
    {"tag": "ja", "name": "日本語", "swiftCase": "japanese"},
]
MESSAGES = {
    "main_cancel": {"androidFile": "strings_main.xml", "appleKeys": {"PassVault": "Cancel", "AutoFill": "Cancel"}},
    "seed_gen_length": {"androidFile": "strings_seed.xml", "appleKeys": {"PassVault": ["Length: %1$lld", "Length: %lld"]},
                        "arguments": ["integer"]},
    "main_password_meets": {"androidFile": "strings_main.xml", "appleKeys": {"PassVault": "Meets the password rules."}},
    "files_title": {"androidFile": "strings_files.xml"},
    "ios_app_version": {"appleKeys": {"PassVault": "App version %@"}, "arguments": ["text"]},
    "ios_permission_face_id": {"appleKeys": {"PassVault/InfoPlist": "NSFaceIDUsageDescription"}},
}
TRANSLATIONS = {
    "en": {"translations": {"main_cancel": "Cancel", "seed_gen_length": "Length: {0}",
                            "main_password_meets": "Password meets the requirements.", "files_title": "File encryption",
                            "ios_app_version": "App version {0}", "ios_permission_face_id": "Unlock your vault with Face ID."},
           "overrides": {"PassVault": {"main_password_meets": "Meets the password rules."}}},
    "ja": {"translations": {"main_cancel": "キャンセル", "seed_gen_length": "長さ: {0}",
                            "main_password_meets": "要件を満たしています。", "files_title": "ファイル暗号化",
                            "ios_app_version": "アプリのバージョン {0}", "ios_permission_face_id": "Face ID で保管庫のロックを解除します。"}},
}


@contextmanager
def project(messages=MESSAGES, translations=TRANSLATIONS, face_id="Unlock your vault with Face ID.", glossary=None):
    """A throwaway repository holding only what the generator reads."""
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        shared = root / "localization/shared"
        shared.mkdir(parents=True)
        manifest = {"languages": LANGUAGES, "androidLibraryLocales": ["zh-rTW"]}
        (root / "localization/locales.json").write_text(json.dumps(manifest, ensure_ascii=False), encoding="utf-8")
        (shared / "messages.json").write_text(json.dumps(messages, ensure_ascii=False), encoding="utf-8")
        (root / "localization/glossary.json").write_text(json.dumps(glossary or {}, ensure_ascii=False), encoding="utf-8")
        for tag, catalog in translations.items():
            (shared / f"{tag}.json").write_text(json.dumps(catalog, ensure_ascii=False), encoding="utf-8")
        (root / "ios").mkdir()
        (root / "ios/project.yml").write_text(f"        INFOPLIST_KEY_NSFaceIDUsageDescription: {face_id}\n", encoding="utf-8")
        original = MODULE["ROOT"]
        MODULE["ROOT"] = root
        try:
            yield root
        finally:
            MODULE["ROOT"] = original


def run(*arguments):
    """The command line, with its output and exit status."""
    output, status = io.StringIO(), 0
    with redirect_stdout(output), redirect_stderr(output):
        try:
            GENERATOR["main"](list(arguments))
        except SystemExit as exit:
            status = exit.code
    return status, output.getvalue()


def git(root, *arguments):
    subprocess.run(["git", "-C", str(root), *arguments], check=True, capture_output=True)


def text(outputs, path):
    return "\n".join(outputs[Path(path)])


class SharedTranslationTest(unittest.TestCase):
    def test_translators_can_reorder_typed_arguments(self):
        arguments = ["integer", "text"]
        text = "{1} · {0} selected"
        self.assertEqual(render(text, arguments, "Android"), "%2$s · %1$d selected")
        self.assertEqual(render(text, arguments, "Apple", "%lld selected · %@"), "%2$@ · %1$lld selected")
        self.assertEqual(render("{0} selected · {1}", arguments, "Apple", "%lld selected · %@"),
                         "%lld selected · %@")

    def test_formatted_percents_stay_literal(self):
        self.assertEqual(render("Downloading {0}%", ["integer"], "Android"), "Downloading %1$d%%")
        self.assertEqual(render("Downloading {0}%", ["integer"], "Apple", "Downloading %lld%%"),
                         "Downloading %lld%%")

    def test_dropped_or_duplicated_arguments_are_rejected(self):
        for text in ("Selection", "{0} {0}", "{1} selected"):
            with self.subTest(text=text), self.assertRaisesRegex(ValueError, "Expected placeholders"):
                render(text, ["integer"], "Android")

    def test_apple_key_must_have_the_same_argument_types(self):
        with self.assertRaisesRegex(ValueError, "different argument signature"):
            render("{0} selected", ["integer"], "Apple", "%@ selected")

    def test_android_resource_escapes(self):
        self.assertEqual(GENERATOR["xml_text"]("Don't use <notes>\nYet."),
                         "Don\\'t use &lt;notes&gt;\\nYet.")
        # Unquoted, Android would collapse the double spaces and trim the trailing one.
        self.assertEqual(GENERATOR["xml_text"]("Drag  ⋮⋮  to reorder"), '"Drag  ⋮⋮  to reorder"')
        self.assertEqual(GENERATOR["xml_text"](", "), '", "')

    def test_apk_has_each_advertised_locale(self):
        locales = [{"tag": "en"}, {"tag": "ja"}, {"tag": "zh-Hant"}]
        verify = GENERATOR["verify_apk_locales"]
        verify(locales, "locales: '--_--' 'de' 'ja' 'zh-Hant'\n")
        with self.assertRaisesRegex(ValueError, "APK is missing locales: zh-Hant"):
            verify(locales, "locales: '--_--' 'ja' 'zh-TW'\n")


class CatalogTest(unittest.TestCase):
    def test_every_native_file_is_written_from_the_catalog(self):
        with project():
            android, ios = GENERATOR["message_outputs"](LANGUAGES)
        main = text(android, "res/values/strings_main.xml")
        self.assertIn('<string name="main_cancel">Cancel</string>', main)
        self.assertIn('<string name="main_password_meets">Password meets the requirements.</string>', main)
        self.assertIn("Edit the JSON files there", main)
        self.assertIn('<string name="seed_gen_length">長さ: %1$d</string>', text(android, "res/values-ja/strings_seed.xml"))
        self.assertIn("files_title", text(android, "res/values-ja/strings_files.xml"))
        self.assertNotIn("ios_app_version", "".join(map("".join, android.values())))

        app = text(ios, "ios/PassVault/en.lproj/Localizable.strings")
        # iOS keeps its own wording where it has an override, and both spellings of a key get the same text.
        self.assertIn('"Meets the password rules." = "Meets the password rules.";', app)
        self.assertIn('"Length: %1$lld" = "Length: %1$lld";', app)
        self.assertIn('"Length: %lld" = "Length: %lld";', app)
        self.assertIn('"App version %@" = "App version %@";', app)
        self.assertNotIn("files_title", app)
        japanese = text(ios, "ios/PassVault/ja.lproj/Localizable.strings")
        self.assertIn('"Meets the password rules." = "要件を満たしています。";', japanese)
        self.assertIn('"Length: %lld" = "長さ: %lld";', japanese)
        # The picker shows every language in its own name.
        self.assertIn('"日本語" = "日本語";', japanese)
        self.assertEqual(text(ios, "ios/AutoFill/ja.lproj/Localizable.strings").count(" = "), 1)

        # English permission texts stay in project.yml; other languages get InfoPlist.strings.
        self.assertNotIn(Path("ios/PassVault/en.lproj/InfoPlist.strings"), ios)
        self.assertIn('"NSFaceIDUsageDescription" = "Face ID で保管庫のロックを解除します。";',
                      text(ios, "ios/PassVault/ja.lproj/InfoPlist.strings"))

    def test_english_permission_text_must_match_project_yml(self):
        with project(face_id="Unlock with Face ID."), self.assertRaisesRegex(ValueError, "INFOPLIST_KEY_NSFaceIDUsageDescription"):
            GENERATOR["message_outputs"](LANGUAGES)

    def test_a_language_missing_a_message_is_rejected(self):
        incomplete = json.loads(json.dumps(TRANSLATIONS))
        del incomplete["ja"]["translations"]["files_title"]
        with project(translations=incomplete), self.assertRaisesRegex(ValueError, r"ja: translations missing \['files_title'\]"):
            GENERATOR["message_outputs"](LANGUAGES)

    def test_an_override_needs_an_apple_key(self):
        stray = json.loads(json.dumps(TRANSLATIONS))
        stray["ja"]["overrides"] = {"PassVault": {"files_title": "ファイル"}}
        with project(translations=stray), self.assertRaisesRegex(ValueError, "override has no matching PassVault key"):
            GENERATOR["message_outputs"](LANGUAGES)

    def test_names_that_stay_as_they_are_cannot_be_translated_or_dropped(self):
        check = GENERATOR["check_text"]
        check("PassVault または age で開けます。", "PassVault or age can open it.")
        check("age 비밀 키가 아닙니다. PassVault를 여세요.", "Not an age secret key. Open PassVault.")
        for translated in ("Dies ist kein Altersgeheimnis.", "이것은 나이 비밀 키가 아닙니다.", "Open Age-Format"):
            with self.assertRaisesRegex(ValueError, "'age' must stay"):
                check(translated, "This is not an age secret key.")
        with self.assertRaisesRegex(ValueError, "'PassVault' must stay"):
            check("Öffnen Sie die App.", "Open PassVault.")
        catalog = json.loads(json.dumps(TRANSLATIONS))
        catalog["en"]["translations"]["files_title"] = "age file encryption"
        catalog["ja"]["translations"]["files_title"] = "年齢ファイル暗号化"
        with project(translations=catalog), self.assertRaisesRegex(ValueError, "ja/files_title: 'age' must stay"):
            GENERATOR["message_outputs"](LANGUAGES)

    def test_machine_translation_debris_is_rejected(self):
        check = GENERATOR["check_text"]
        for debris in ("リマインダーを削除@info:whatsthis", "เตือนความจำ@ info: whatsthis", "aujourd &apos; hui",
                       "キーボードの上にログインを表示する(L)", "키보드 위에 로그인을 보이기( S)"):
            with self.assertRaisesRegex(ValueError, "debris"):
                check(debris, "Remove reminder")
        override = json.loads(json.dumps(TRANSLATIONS))
        override["ja"]["overrides"] = {"PassVault": {"main_password_meets": "要件を満たしています &amp; OK"}}
        with project(translations=override), self.assertRaisesRegex(ValueError, "ja/main_password_meets: machine-translation debris"):
            GENERATOR["message_outputs"](LANGUAGES)

    def test_stray_marks_at_the_end_are_rejected(self):
        check = GENERATOR["check_text"]
        check("Choisissez « Déverrouiller PassVault »", "Choose “Unlock PassVault”")
        check("Required *", "Required *")
        for translated, error in (("Passwort generieren »", "stray '»'"), ("Sicherheitscode *", "stray '\\*'"),
                                  ("Contraseña actual *", "stray '\\*'")):
            with self.assertRaisesRegex(ValueError, error):
                check(translated, "Generate password")

    def test_glossary_terms_must_be_used(self):
        check = GENERATOR["check_text"]
        glossary = {"terms": {"decoy vault": "デコイ保管庫"}}
        check("デコイ保管庫を設定", "Set up decoy vault", glossary)
        check("設定", "Set up", glossary)
        with self.assertRaisesRegex(ValueError, "'decoy vault' must be 'デコイ保管庫'"):
            check("おとりの保管庫", "Decoy vault", glossary)
        catalog = json.loads(json.dumps(TRANSLATIONS))
        catalog["en"]["translations"]["files_title"] = "Remove decoy vault"
        catalog["ja"]["translations"]["files_title"] = "おとりの保管庫を削除"
        with project(translations=catalog, glossary={"ja": glossary}), \
                self.assertRaisesRegex(ValueError, "ja/files_title: 'decoy vault' must be"):
            GENERATOR["message_outputs"](LANGUAGES)

    def test_glossary_words_that_mistranslate_a_term_are_rejected(self):
        check = GENERATOR["check_text"]
        glossary = {"avoid": ["周波数", "Decoy"]}
        check("バックアップ頻度", "Frequency", glossary)
        for translated in ("周波数", "Decoy-Passwort ändern", "Changer le mot de passe de decoy"):
            with self.assertRaisesRegex(ValueError, "mistranslates a term"):
                check(translated, "Frequency", glossary)
        override = json.loads(json.dumps(TRANSLATIONS))
        override["ja"]["overrides"] = {"PassVault": {"main_password_meets": "周波数を満たしています。"}}
        with project(translations=override, glossary={"ja": glossary}), \
                self.assertRaisesRegex(ValueError, "ja/main_password_meets: '周波数' mistranslates"):
            GENERATOR["message_outputs"](LANGUAGES)

    def test_glossary_names_translated_languages_only(self):
        for tag, entry, error in (("de", {}, "'de' is not a translated language"),
                                  ("en", {}, "'en' is not a translated language"),
                                  ("ja", {"words": []}, "unknown sections")):
            with project(glossary={tag: entry}), self.assertRaisesRegex(ValueError, error):
                GENERATOR["message_outputs"](LANGUAGES)

    def test_ids_are_android_names_or_say_they_are_ios_only(self):
        check = GENERATOR["check_definitions"]
        check(MESSAGES, {"English"})
        for messages, error in (
            ({"app_version": {"appleKeys": {"PassVault": "App version %@"}}}, "ios_ name"),
            ({"ios_cancel": {"androidFile": "strings_main.xml"}}, "ios_ name"),
            ({"main_cancel": {}}, "needs an androidFile"),
            ({"main_cancel": {"androidFile": "strings_language_names.xml"}}, "invalid Android resource file"),
            ({"main_cancel": {"androidFile": "strings_main.xml", "appleKeys": {"Widget": "Cancel"}}}, "invalid Apple keys"),
            ({"main_cancel": {"androidFile": "strings_main.xml", "appleKeys": {"PassVault": "Cancel"}},
              "seed_cancel": {"androidFile": "strings_seed.xml", "appleKeys": {"PassVault": "Cancel"}}}, "already belongs to main_cancel"),
            ({"ios_english": {"appleKeys": {"PassVault": "English"}}}, "language name"),
            ({"ios_prompt": {"appleKeys": {"PassVault/InfoPlist": "NSCameraUsageDescription"}, "arguments": ["text"]}}, "take no arguments"),
        ):
            with self.subTest(messages=messages), self.assertRaisesRegex(ValueError, error):
                check(messages, {"English"})


class CommandTest(unittest.TestCase):
    def test_android_writes_only_into_the_folders_gradle_gives_it(self):
        with project() as root, tempfile.TemporaryDirectory() as output:
            res, kotlin = Path(output) / "res", Path(output) / "kotlin"
            self.assertEqual(run("android", "--res", str(res), "--kotlin", str(kotlin))[0], 0)
            self.assertEqual(sorted(str(p.relative_to(output)) for p in Path(output).rglob("*") if p.is_file()), [
                "kotlin/app/passvault/SupportedLanguages.kt", "res/values-ja/strings_files.xml", "res/values-ja/strings_main.xml",
                "res/values-ja/strings_seed.xml", "res/values/strings_files.xml", "res/values/strings_language_names.xml",
                "res/values/strings_main.xml", "res/values/strings_seed.xml", "res/xml/locales_config.xml"])
            self.assertIn('"ja" to R.string.main_language_japanese', (kotlin / "app/passvault/SupportedLanguages.kt").read_text())
            self.assertIn('<locale android:name="ja" />', (res / "xml/locales_config.xml").read_text())
            self.assertEqual(sorted(str(p.relative_to(root)) for p in root.rglob("*") if p.is_file() and "localization" not in p.parts),
                             ["ios/project.yml"])

    def test_ios_writes_in_place_and_drops_files_the_catalog_no_longer_makes(self):
        with project() as root:
            stale = root / "ios/AutoFill/fr.lproj/Localizable.strings"
            stale.parent.mkdir(parents=True)
            stale.write_text("old\n", encoding="utf-8")
            self.assertEqual(run("ios")[0], 0)
            self.assertFalse(stale.parent.exists())
            self.assertIn('"Cancel" = "キャンセル";', (root / "ios/AutoFill/ja.lproj/Localizable.strings").read_text())
            self.assertIn("case japanese", (root / "ios/Sources/VaultCore/AppLanguage.swift").read_text())

    def test_check_writes_nothing_and_rejects_string_files_kept_in_the_source_tree(self):
        with project() as root:
            self.assertEqual(run("ios")[0], 0)
            (root / ".gitignore").write_text("ios/*/*.lproj/*.strings\n", encoding="utf-8")
            git(root, "init", "-q")
            status, output = run("check")
            self.assertEqual(status, 0, output)

            swift = root / "ios/Sources/VaultCore/AppLanguage.swift"
            swift.write_text(swift.read_text().replace("japanese", "nihongo"), encoding="utf-8")
            hand_written = root / "android/app/src/main/res/values-ja/strings_main.xml"
            hand_written.parent.mkdir(parents=True)
            hand_written.write_text("<resources/>\n", encoding="utf-8")
            git(root, "add", "-f", "ios/PassVault/ja.lproj/Localizable.strings")
            (root / ".gitignore").write_text("", encoding="utf-8")
            status, output = run("check")
            self.assertEqual(status, 1)
            self.assertIn("AppLanguage.swift: out of date", output)
            self.assertIn("values-ja/strings_main.xml: Gradle generates this", output)
            self.assertIn("ios/PassVault/ja.lproj/Localizable.strings: generated at build time; remove it from git", output)
            self.assertIn("ios/AutoFill/ja.lproj/Localizable.strings: not ignored by .gitignore", output)
            self.assertIn("nihongo", swift.read_text(), "check leaves files alone")

    def test_check_verifies_the_apk_locales(self):
        with project() as root, tempfile.NamedTemporaryFile("w", suffix=".txt") as badging:
            self.assertEqual(run("ios")[0], 0)
            badging.write("locales: '--_--'\n")
            badging.flush()
            status, output = run("check", "--android-badging", badging.name)
            self.assertEqual(status, 1)
            self.assertIn("APK is missing locales: ja", output)


if __name__ == "__main__":
    unittest.main()
