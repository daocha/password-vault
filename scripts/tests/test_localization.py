import runpy
import tempfile
import unittest
from pathlib import Path


SCRIPT = Path(__file__).resolve().parents[1] / "generate-localizations.py"
GENERATOR = runpy.run_path(str(SCRIPT))
render = GENERATOR["native_message"]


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

    def test_replacing_generated_lines_preserves_native_entries_on_each_side(self):
        with tempfile.TemporaryDirectory() as directory:
            resource = Path(directory) / "Localizable.strings"
            resource.write_text('before\n// start\nold\n// end\nafter\n', encoding="utf-8")
            contents = GENERATOR["replace_block"](resource, "// start", "// end", ["new"])
            self.assertEqual(contents, ["before", "// start", "new", "// end", "after"])

    def test_apk_has_each_advertised_locale(self):
        locales = [{"tag": "en"}, {"tag": "ja"}, {"tag": "zh-Hant"}]
        verify = GENERATOR["verify_apk_locales"]
        verify(locales, "locales: '--_--' 'de' 'ja' 'zh-Hant'\n")
        with self.assertRaisesRegex(ValueError, "APK is missing locales: zh-Hant"):
            verify(locales, "locales: '--_--' 'ja' 'zh-TW'\n")


if __name__ == "__main__":
    unittest.main()
