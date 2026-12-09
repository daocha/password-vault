# age files for the tests

`age-testkit/` is copied unchanged from [C2SP/CCTV](https://github.com/C2SP/CCTV) (`age/testdata`, commit `4448f2097b2daa812c91a26141f9f36c2096b9ca`),
available under 0BSD, CC0 1.0 or the Unlicense. Each file is a text header (`expect`, `payload` SHA-256, `identity`, …), an empty line,
then an age file, optionally zlib-compressed or ASCII-armored. `AgeInstrumentedTest` opens them on Android. The tests in `agelib/` read
the same files from the module `go.mod` pins, so that copy is updated with it.

`age-before-go/` holds files written by PassVault 2026.12.02, which had its own implementation of age, with the throwaway keys they were
encrypted to. The number in each name is the size of the contents, whose byte *i* is `(i * 31 + 7) mod 256`. They must open for good.

`age-spec/hybrid-key.txt` is the post-quantum identity and its recipient from the age specification ([c2sp.org/age](https://c2sp.org/age)).

These notes are not in the folders because the Android tests pack those as assets.
