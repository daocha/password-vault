"""The age library in the app must be the official one, at the versions agelib/go.sum names.
Run: python3 -m unittest discover -s scripts/tests -v
"""
from pathlib import Path
import os
import re
import subprocess
import tempfile
import unittest

PROJECT = Path(__file__).resolve().parents[2]
BUILD = PROJECT / "agelib/build-android.sh"
GOOD = "dep\tfilippo.io/age\tv1.4.0\th1:good="


class AgeLibraryTest(unittest.TestCase):
    def build(self, built, toolchain="go1.27.5", go_home=None):
        """Runs the real script with stand-ins for Go, gomobile and jar; `built` is what the libraries say they are made of."""
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            module = root / "agelib"
            module.mkdir()
            (module / "build-android.sh").write_text(BUILD.read_text())
            (module / "go.mod").write_text("module passvault/agelib\n\ntoolchain go1.27.5\n")
            (module / "go.sum").write_text("filippo.io/age v1.4.0 h1:good=\nfilippo.io/age v1.4.0/go.mod h1:other=\n")
            (module / "agelib.go").write_text("package agelib\n")
            ndk = re.search(r"^ndk_version=(\S+)$", BUILD.read_text(), re.M).group(1)
            (root / "sdk/ndk" / ndk).mkdir(parents=True)
            tools = root / "tools/bin"
            tools.mkdir(parents=True)
            (root / "report").write_text(f"lib.so: {toolchain}\n\t{built}\n\tdep\tpassvault/agelib\tv0.0.0\n")
            # "go build -o DIR/ …" puts gomobile where the script expects it; "go version -m" gives the report.
            (tools / "go").write_text('#!/bin/sh\necho "HOME=$HOME" >&2\ncase "$1" in\n'
                                      f'build) mkdir -p "$3"; cp "{tools}/fake" "$3/gomobile";;\n'
                                      f'version) cat "{root}/report";;\nesac\n')
            (tools / "fake").write_text('#!/bin/sh\nwhile [ "$1" != -o ]; do shift; done\necho library > "$2"\n')
            (tools / "jar").write_text('#!/bin/sh\nfor a in arm64-v8a armeabi-v7a x86 x86_64; do mkdir -p jni/$a; : > jni/$a/libgojni.so; done\n')
            for tool in tools.iterdir():
                tool.chmod(0o755)
            out = root / "out/agelib.aar"
            environment = {"PATH": os.environ["PATH"], "GO": str(tools / "go"), "JAVA_HOME": str(root / "tools"), "ANDROID_HOME": str(root / "sdk"), "HOME": "/real-home"}
            if go_home:
                environment["GO_HOME"] = str(root / go_home)
            result = subprocess.run(["bash", str(module / "build-android.sh"), str(out)], env=environment, capture_output=True, text=True)
            self.assertEqual(result.returncode == 0, out.exists(), result.stderr)
            return result

    def test_accepts_what_go_sum_names(self):
        result = self.build(GOOD)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_go_keeps_its_files_out_of_the_home_folder_when_asked(self):
        self.assertIn("HOME=/real-home", self.build(GOOD).stderr)
        moved = self.build(GOOD, go_home="go-home")
        self.assertEqual(moved.returncode, 0, moved.stderr)
        self.assertRegex(moved.stderr, r"HOME=\S+/go-home")
        self.assertNotIn("/real-home", moved.stderr)

    def test_refuses_anything_else(self):
        for built, reason in (
            (GOOD + "\n\tdep\tgolang.org/x/crypto\tv9.9.9\th1:new=", "golang.org/x/crypto v9.9.9 h1:new="),  # a version we did not pin
            ("dep\tfilippo.io/age\tv1.4.0\th1:changed=", "h1:changed="),  # the right version with other contents
            ("dep\tfilippo.io/age\tv1.4.0/go.mod\th1:good=", "filippo.io/age v1.4.0/go.mod"),
            ("dep\texample.org/age\tv1.4.0\th1:good=", "cannot tell"),
            ("", "cannot tell"),
        ):
            result = self.build(built)
            self.assertEqual(result.returncode, 1, built)
            self.assertIn(reason, result.stderr)
        self.assertIn("not built with", self.build(GOOD, toolchain="go1.20").stderr)

    def test_only_one_place_names_the_ndk(self):
        ndk = re.search(r"^ndk_version=(\S+)$", BUILD.read_text(), re.M).group(1)
        for path in list((PROJECT / "scripts").glob("*.sh")) + list((PROJECT / ".github").rglob("*.yml")) + [PROJECT / "android/app/build.gradle.kts"]:
            self.assertNotIn(ndk, path.read_text(), path)

    def test_minimum_android_version_matches_the_app(self):
        app = re.search(r"minSdk = (\d+)", (PROJECT / "android/app/build.gradle.kts").read_text()).group(1)
        self.assertEqual(app, re.search(r"^min_sdk=(\d+)$", BUILD.read_text(), re.M).group(1))


if __name__ == "__main__":
    unittest.main()
