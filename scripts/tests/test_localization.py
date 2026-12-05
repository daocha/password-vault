import json
import runpy
import tempfile
import unittest
from contextlib import contextmanager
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
def project(messages=MESSAGES, translations=TRANSLATIONS, face_id="Unlock your vault with Face ID."):
    """A throwaway repository holding only what the generator reads."""
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        shared = root / "localization/shared"
        shared.mkdir(parents=True)
        (shared / "messages.json").write_text(json.dumps(messages, ensure_ascii=False), encoding="utf-8")
        for tag, catalog in translations.items():
            (shared / f"{tag}.json").write_text(json.dumps(catalog, ensure_ascii=False), encoding="utf-8")
        for folder in ("android/app/src/main/res/values", "android/app/src/main/res/values-ja",
                       "ios/PassVault/en.lproj", "ios/PassVault/ja.lproj", "ios/AutoFill/en.lproj", "ios/AutoFill/ja.lproj"):
            (root / folder).mkdir(parents=True)
        (root / "ios/project.yml").write_text(f"        INFOPLIST_KEY_NSFaceIDUsageDescription: {face_id}\n", encoding="utf-8")
        original = MODULE["ROOT"]
        MODULE["ROOT"] = root
        try:
            yield root
        finally:
            MODULE["ROOT"] = original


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
            outputs = GENERATOR["message_outputs"](LANGUAGES)
        main = text(outputs, "android/app/src/main/res/values/strings_main.xml")
        self.assertIn('<string name="main_cancel">Cancel</string>', main)
        self.assertIn('<string name="main_password_meets">Password meets the requirements.</string>', main)
        self.assertIn("Edit the JSON files there", main)
        self.assertIn('<string name="seed_gen_length">長さ: %1$d</string>',
                      text(outputs, "android/app/src/main/res/values-ja/strings_seed.xml"))
        self.assertIn("files_title", text(outputs, "android/app/src/main/res/values-ja/strings_files.xml"))
        self.assertNotIn("ios_app_version", "".join(text(outputs, path) for path in outputs if "android" in str(path)))

        app = text(outputs, "ios/PassVault/en.lproj/Localizable.strings")
        # iOS keeps its own wording where it has an override, and both spellings of a key get the same text.
        self.assertIn('"Meets the password rules." = "Meets the password rules.";', app)
        self.assertIn('"Length: %1$lld" = "Length: %1$lld";', app)
        self.assertIn('"Length: %lld" = "Length: %lld";', app)
        self.assertIn('"App version %@" = "App version %@";', app)
        self.assertNotIn("files_title", app)
        japanese = text(outputs, "ios/PassVault/ja.lproj/Localizable.strings")
        self.assertIn('"Meets the password rules." = "要件を満たしています。";', japanese)
        self.assertIn('"Length: %lld" = "長さ: %lld";', japanese)
        # The picker shows every language in its own name.
        self.assertIn('"日本語" = "日本語";', japanese)
        self.assertEqual(text(outputs, "ios/AutoFill/ja.lproj/Localizable.strings").count(" = "), 1)

        # English permission texts stay in project.yml; other languages get InfoPlist.strings.
        self.assertNotIn(Path("ios/PassVault/en.lproj/InfoPlist.strings"), outputs)
        self.assertIn('"NSFaceIDUsageDescription" = "Face ID で保管庫のロックを解除します。";',
                      text(outputs, "ios/PassVault/ja.lproj/InfoPlist.strings"))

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

    def test_hand_written_resource_files_are_rejected(self):
        with project() as root:
            outputs = GENERATOR["message_outputs"](LANGUAGES)
            for path in outputs:
                (root / path).write_text("generated\n", encoding="utf-8")
            GENERATOR["check_unmanaged"](LANGUAGES, outputs)
            extra = root / "android/app/src/main/res/values-ja/strings_extra.xml"
            extra.write_text("<resources/>\n", encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "strings_extra.xml"):
                GENERATOR["check_unmanaged"](LANGUAGES, outputs)
            extra.unlink()
            (root / "ios/AutoFill/fr.lproj").mkdir()
            with self.assertRaisesRegex(ValueError, "fr.lproj: not a language"):
                GENERATOR["check_unmanaged"](LANGUAGES, outputs)


if __name__ == "__main__":
    unittest.main()
