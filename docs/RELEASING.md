# Releasing PassVault for Android

PassVault ships two Android builds of the same app, `app.passvault.mobile`:

| Build | Gradle variant | Updates through | Network |
|---|---|---|---|
| GitHub sideload APK | `release` | GitHub Releases, in the app | `INTERNET` and `REQUEST_INSTALL_PACKAGES`, for updates only |
| Google Play | `playRelease` | Google Play | none |

Both are signed with **one key**, and Play App Signing holds that same key, so a phone can move between the
GitHub and Play builds without uninstalling and keeps its vault.

## Toolchain

On the maintainer's Mac, use the portable toolchain from `AGENTS.md`; nothing is installed:

```bash
T=/private/tmp/android-tools
export JAVA_HOME=$(echo $T/jdk-17*/Contents/Home) ANDROID_HOME=$T/android-sdk GRADLE_USER_HOME=$T/gradle-home
```

The release scripts also need the GitHub CLI, logged in once with `gh auth login`.

## Signing key

| Setting | Default | Environment |
|---|---|---|
| Keystore | `~/.passvault-signing/passvault-upload.jks` | `PASSVAULT_KEYSTORE` |
| Alias | `upload` | `PASSVAULT_KEY_ALIAS` |
| Keystore password | asked for, hidden | `PASSVAULT_KEYSTORE_PASSWORD` |
| Key password | asked for (Enter = keystore password) | `PASSVAULT_KEY_PASSWORD` |
| Rotation lineage | `~/.passvault-signing/lineage.bin` | `PASSVAULT_LINEAGE` |

The name "upload" is historical: this is the app's only signing key, for GitHub and Play alike.

- If the key is on another computer, copy the `.jks` (and `lineage.bin`, if there is one) over directly, e.g.
  AirDrop or USB, never through email, chat or cloud sync. Keep it `chmod 600`, or point `PASSVAULT_KEYSTORE` at it.
- When no keystore is found, the scripts offer to create one. **Say no if you already have a key**: a new key
  cannot update existing installs.
- Back the keystore and its password up in two places, one offline. Losing it ends updates for GitHub installs.
- Gradle never receives the passwords: it runs code from every plugin and library it downloads, so it builds
  unsigned, and `apksigner` or `jarsigner` signs its output after it exits.
- `android/gradle/verification-metadata.xml` lists the SHA-256 of every Gradle plugin and library, and
  `distributionSha256Sum` pins Gradle itself, so a download that changed fails the build. After changing a dependency,
  run `scripts/update-gradle-verification.sh` and read the diff: only the packages you meant to change should move.
  CI installs XcodeGen with `scripts/install-xcodegen.sh`, which checks a pinned hash.
- `scripts/print-signing-fingerprint.sh [cert.pem]` prints the key's SHA-256 fingerprint (to compare with Play's
  **App integrity** page or to register the app for Android developer verification). It needs only a JDK or
  openssl, not the Android SDK, and never creates a key.

`scripts/rotate-signing-key.sh` makes the key the successor of an older one (by default the Android debug key) so
phones with builds signed by the old key update in place. The lineage is attached to the GitHub APK only.

## GitHub release

```bash
scripts/release-github.sh                     # asks for the version; add --play to build the Play bundle too
scripts/release-github.sh --version 2026.11.2 --play
```

1. Checks that tracked files are committed and nothing untracked sits in `android/` or `scripts/` (files elsewhere,
   such as release notes at the root, are fine), that `gh` is logged in, and that the tag is new.
2. A new version name raises `versionCode` by one (or use `--version-code`).
3. Runs every test first (see "Tests before signing" below), then builds and verifies the APK
   (`build-android-release.sh`): signer, package, version, not debuggable. With `--play`, also builds the bundle
   (`build-android-play.sh`) from the same source.
4. Asks before publishing, then commits the version, tags `vX.Y.Z` and pushes branch and tag together: if the push is
   refused (e.g. protected `main`), nothing is pushed and the tag is removed. Merge the version commit through a
   pull request, then run again from the merged branch with the same `--version`.
5. Uploads the APK and SHA256SUMS to a draft release, then publishes it (`--draft` keeps it a draft).

`--dry-run` builds and verifies without any Git or GitHub writes. Other options: `--prerelease`, `--notes-file`,
`--skip-tests`. Outputs go to `dist/`.

### Tests before signing

Every test runs before anything is signed or archived, and none of them receives the signing passwords. In a
terminal the script asks for the keystore password first, so a wrong one fails at once.

1. Android unit tests and release lint (with `--play`, also the Play variant's lint): `scripts/test-android-release.sh`.
2. The instrumented tests (`:app:connectedQaAndroidTest`, the emulator-only `qa` variant) on one test device:
   `scripts/test-android-device.sh`. They remove the PassVault QA app and its test vaults afterwards; the debug and
   release apps are never touched. Choose the device with:
   - `ANDROID_AVD=<name>`: that emulator, started headless when it is not running and stopped afterwards
     (`ANDROID_AVD_HOME` selects the AVD folder, `ANDROID_EMULATOR_PORT` its port and `ANDROID_EMULATOR_OPTIONS`
     adds emulator flags);
   - `ANDROID_SERIAL=<id>`: that connected device, phone or emulator;
   - otherwise the only connected device. A phone needs confirmation in a terminal, and several devices need one of
     the settings above.

   Keystore keys need a secure lock screen. An emulator without one gets the PIN 1234 for the tests and loses it
   afterwards; an emulator that already has 1234 keeps it and is unlocked with it when its storage is still locked
   after a boot. An emulator with any other lock stops the release. A phone's lock is never changed: it needs a
   screen lock of its own and must be unlocked.
3. With `--app-store`, the iOS checks from `run_ios_tests` in `release-settings.sh` (`swift test` and
   `swift run vault-security-checks`).

A missing device or a failed test stops the release before any signing, tagging, pushing or publishing. The tests
also run with `--dry-run`. Only `--skip-tests` bypasses them; use it only after testing the exact source revision.

### Output paths

Before editing version metadata or building, `release-github.sh` checks that the output paths for the requested version and build number are unused. This also applies to dry runs. It checks the APK and checksums, the bundle and mapping with `--play`, and the archive and export directory with `--app-store`; publishing also checks the generated notes path unless `--notes-file` is supplied. Move conflicting outputs aside before retrying. Other versions and outputs for unselected platforms may remain in `dist/`. To retry only an Apple upload, use `build-ios-app-store.sh --upload-archive PATH` with the existing archive.

## Google Play

```bash
scripts/build-android-play.sh                 # or release-github.sh --play, to match a GitHub release
```

It writes `dist/PassVault-<version>-<code>-play.aab` and `...-play-mapping.txt`, and checks that the bundle is signed
with the key and that the Play build requests neither `INTERNET` nor `REQUEST_INSTALL_PACKAGES`. It prints the key's
SHA-256 in the form Play Console shows.

### First upload (once)

1. Play Console: create the app (free, app), then complete **Policy → App content**: privacy policy URL, app access
   (no account; reviewers create their own vault), ads (none), content rating, target audience, data safety (no data
   collected or shared). After the first upload, also the foreground service declaration for the clipboard clearer
   (`specialUse`).
2. Store listing: descriptions, 512×512 icon, 1024×500 feature graphic, phone screenshots. Release builds block
   screenshots, so take them from the debug build with a test vault.
3. **Testing → Internal testing → Create new release.** At app signing choose **Change app signing key → Export and
   upload a key from Java keystore**. Download `pepk.jar` and the encryption key from that page and run:

   ```bash
   java -jar pepk.jar --keystore="$PASSVAULT_KEYSTORE" --alias=upload --output=encrypted_private_key.zip \
     --include-cert --rsa-aes-encryption --encryption-key-path=encryption_public_key.pem
   ```

   Upload the zip, then delete it and `pepk.jar`. Do not register a separate upload key: the same key signs the
   bundle. This choice is permanent; if Google generates the key instead, Play and GitHub installs can never
   update each other.
4. Upload the `.aab`, and the mapping file under **App bundle explorer → Downloads**. In **App integrity**, check
   that the app signing key's SHA-256 is the one `build-android-play.sh` printed.
5. Install from the internal test link on a phone that has the GitHub build: Play must offer **Update**.
6. Personal developer accounts need a closed test with at least 12 testers for 14 days before production access.

### Every later release

Run `scripts/release-github.sh --play`, then upload the bundle and its mapping file to Play. Both builds share one
`versionCode` sequence; Play rejects a code it has already seen.

## Testing the release scripts

Everything specific to PassVault (app name, package, key defaults, build directories, forbidden Play permissions,
release notes, source checks, the device test task and how to prepare the test device, the iOS scheme and test
command) is in `scripts/release-settings.sh`.

Test the scripts with `for script in scripts/*.sh; do bash -n "$script" || exit; done` and `python3 -m unittest discover -s scripts/tests -v`.

## iOS App Store / TestFlight

Use full Xcode 26+ with the iOS 26+ SDK, XcodeGen, Python 3, and a paid Apple Developer team.
Install these yourself; the App Store script installs nothing. In Xcode Settings > Accounts, sign in
and select the team. Set `DEVELOPMENT_TEAM` to the ten-character team ID. Alternatively set all three
of `ASC_KEY_PATH` (private `.p8` file outside the repository), `ASC_KEY_ID`, and `ASC_ISSUER_ID` for a
team App Store Connect API key with provisioning permissions.

For automatic setup, put `DEVELOPMENT_TEAM` and, when using an API key, all three `ASC_*`
settings in the repository-root `.env` (see `.env.example`). Existing `scripts/.env` files are
also supported. Both `release-github.sh --app-store` and `build-ios-app-store.sh` load these
four Apple settings and export them to child processes. Other `.env` keys are ignored by
this loader. Exported variables take priority over `scripts/.env`, which takes priority over
root `.env`. No `.env` file is required when the variables are already exported; Android-only
releases do not load Apple settings. Missing or invalid signing settings explain how to fix them.

Use one `KEY=value` assignment per line; optional `export`, single/double quotes, blank lines,
comments and Windows line endings are supported. Values are literal: no command substitution
or general variable expansion is performed. A leading `~`, `$HOME` or `${HOME}` in unquoted
or double-quoted values is expanded to the user's home directory. Keep `.env` and private
keys out of Git. The `.p8` key path must exist on the machine running the release.

```bash
# With Apple signing settings in .env or scripts/.env:
./scripts/build-ios-app-store.sh --check
./scripts/build-ios-app-store.sh
# Or build alongside the Android GitHub release (also add --play for the Play bundle):
./scripts/release-github.sh --version 2026.11.2 --app-store
```

The App Store build takes `versionName` and `versionCode` from `android/app/build.gradle.kts` and
passes them to Xcode as `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`, for the app and its AutoFill extension
alike (other builds use the `1.0` (1) fallback in `ios/project.yml`); the build stops if they differ in the archive. App Store versions must
have three numeric components without a beta suffix. The current single-component build number
must be 1–9999, and every new uploaded build needs an unused, increasing number. To rebuild the same
version after an upload, increase the version code in a branch and merge that metadata through a PR.
Do not reuse an existing GitHub tag. `--skip-tests` skips the Swift package checks too. In a combined
`release-github.sh --app-store` run they run first, with the Android tests, before anything is signed.

Outputs are `dist/PassVault-VERSION-CODE.xcarchive` and
`dist/PassVault-VERSION-CODE-app-store/PassVault.ipa`. Keep the archive, including its dSYMs, for crash reports.
The build refuses to overwrite either output. Move failed/local artifacts aside before rebuilding.
The default checks run Swift package tests; run simulator and real-device app checks before submission.

`--app-store` builds the archive and IPA, then uploads the archive to App Store Connect after the GitHub release succeeds. It does not submit for review or add the IPA to GitHub.
`--dry-run --app-store` builds locally without uploading.
Export and signing may contact Apple to obtain provisioning assets even during a dry run.
For iOS-only builds or to retry a failed upload, upload the **existing** archive without rebuilding:

```bash
./scripts/build-ios-app-store.sh --upload-archive dist/PassVault-2026.11.2-CODE.xcarchive
```

Replace `CODE` with the build number printed by the build. Upload retries use the same archive;
if processing already succeeded in App Store Connect, do not upload it again. Archive bundle ID
and team are checked before export/upload. Xcode keeps the build number unchanged.

The app embeds its AutoFill extension (`app.passvault.mobile.autofill`). Both use the app group
`group.app.passvault.mobile` and the AutoFill Credential Provider capability (debug builds use `.debug` in all three
names). Automatic signing registers the extension's ID, the group and the capabilities the first time it archives. The
manual signed test build (`test-builds.yml`) needs a second provisioning profile for the extension, in the
`IOS_AUTOFILL_PROVISIONING_PROFILE_BASE64` secret; without it the job builds the unsigned IPA.

Before uploading, register the release bundle ID in Apple Developer and create its iOS app record
in App Store Connect. After processing, test with TestFlight, complete the listing, iPhone/iPad
screenshots, privacy policy and App Privacy answers, age rating, price/availability (leave France out; see
export compliance below), select the build and submit for App Review in App Store Connect. Uploading does not
submit for review or release the app.

In PassVault on iOS, Settings → Updates → Check for updates opens the public PassVault listing in
the App Store. The App Store determines availability and installs updates. This also opens the public
listing from development and TestFlight builds. TestFlight manages beta updates separately.
To verify a release on an iPhone or iPad, open the listing from an older App Store build and confirm
that the App Store offers the newer version when available. Install it, then reopen PassVault and
check the installed version in Settings.

### Export compliance

The app's Info.plist sets `ITSAppUsesNonExemptEncryption` to `NO`, so App Store Connect asks no
encryption questions for new builds. Apple defines `NO` as encryption that is "exempt from export
compliance documentation requirements", not as no encryption. That holds for PassVault while both of
these stay true:

- **Only standard, published algorithms.** libsodium's XChaCha20-Poly1305, Argon2id, X25519,
  BLAKE2b and sealed boxes (XSalsa20-Poly1305); the IETF ChaCha20 and scrypt used for age files; and
  Salsa20, used only to read KeePass imports on iOS. XChaCha20, XSalsa20 and Salsa20 are not adopted
  by a standards body, but they are published, so they are not "non-standard cryptography" under
  15 CFR § 772.1, which also requires that an algorithm "have not otherwise been published". For
  standard algorithms Apple asks for no US document; a CCATS is required only for proprietary ones.
- **Not sold in France.** For standard algorithms not provided by iOS, the one document Apple asks for is
  the French encryption declaration, and only for distribution in France. Leave France out of the App
  Store availability.

If either changes (an unpublished algorithm, or adding France), set the key back to `YES`, answer the
questionnaire under App Information → App Encryption Documentation, and upload what it asks for
before submitting.

If App Store Connect shows the encryption questions for a build (one uploaded with `YES`), choose
"Standard encryption algorithms instead of, or in addition to, using or accessing the encryption
within Apple's operating system". Never choose the proprietary option: it asks for a CCATS that
PassVault does not need.

US export law needs no approval for this: the app is mass-market software that classifies itself as
ECCN 5D992.c. Apple notes that an app with exempt encryption "might alternatively be required to submit
a year-end self-classification report". BIS dropped that report for most mass-market items in 2021,
but it costs nothing, so file it each year by 1 February for the previous year: one row (PassVault, ECCN
5D992.c, the mass-market authorization type) in the format of
[BIS's annual self-classification report](https://www.bis.gov/learn-support/encryption-controls/annual-self-classification-report),
emailed to the addresses on that page. Nobody replies or approves it. This is not legal advice; ask an
export-control lawyer if the app's encryption changes.

References: [complying with encryption export regulations](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations),
[Apple's documentation table](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/),
[15 CFR § 772.1](https://www.ecfr.gov/current/title-15/subtitle-B/chapter-VII/subchapter-C/part-772/section-772.1),
[BIS mass market](https://www.bis.gov/learn-support/encryption-controls/mass-market).

### App Store upload validation failures

**Missing supported orientations:** The generated app Info.plist declares all four orientations
for iPhone and iPad, including the iPad-specific key, to support iPad multitasking.

Fixing it requires rebuilding the archive: `--upload-archive` exports the existing signed app
and cannot insert missing metadata. Preserve the failed archive and export directory by moving
them aside before rebuilding with `scripts/build-ios-app-store.sh`. Keep version `2026.11.3`
if that is the App Store version you intend to upload. If Apple already accepted the build
number, increase `versionCode` through a PR first. Do not recreate the published GitHub tag
or rerun the combined GitHub release to repair an iOS-only upload.

After rebuilding, upload the new archive using `--upload-archive` as shown above. Confirm its
app Info.plist contains `ITSAppUsesNonExemptEncryption` set to `NO` and
`UISupportedInterfaceOrientations` / `UISupportedInterfaceOrientations~ipad` with all four
orientations before retrying.

References: [Apple SDK requirements](https://developer.apple.com/news/upcoming-requirements/?id=04282026a),
[create the app record](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/),
[upload builds](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/),
[submit for review](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app/).
