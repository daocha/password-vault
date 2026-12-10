# Working in this repository

PassVault is an offline password vault for Android (`android/`) and iOS (`ios/`). The app holds secrets: keep
it offline. Only the GitHub sideload build (`src/release`) and a debug build given a LAN update server
(`src/lanUpdate`) may have the INTERNET permission, and only to update themselves.

`main` is protected: make every change on a branch and open a pull request.

## Building and testing

- Android: `./gradlew :app:testDebugUnitTest :app:assembleDebug :app:lintDebug` in `android/` (CI runs all three).
  Instrumented tests run on an emulator with the emulator-only `qa` variant: `:app:connectedQaAndroidTest`.
- Age library: `go test ./...` in `agelib/`. Gradle builds it for Android (needs Go and the NDK); `docs/FILE-ENCRYPTION.md` says how to
  update it.
- iOS: `python3 scripts/generate-localizations.py ios`, then `swift run vault-security-checks` in `ios/` (needs Xcode).
- After changing a Gradle dependency or plugin, run `scripts/update-gradle-verification.sh`; the build checks every
  download against `android/gradle/verification-metadata.xml`.
- Interface text for both apps lives in `localization/` (see its README); edit the JSON there. The Android string
  resources and iOS `.strings` files are generated from it during the build and are not kept in git.

## Keeping Android and iOS the same

The two apps should behave the same. By default, a change the user asks for goes into both `android/` and
`ios/`, with tests on each, even when the request mentions one platform in passing ("on Android the list...")
or the problem was found on one phone. There are two exceptions:

- The user explicitly limits the change to one platform ("Android only", "don't touch iOS"). Follow that, and
  say in your reply and in the pull request that the platforms now differ.
- The feature is left out of one platform on purpose, as `docs/FEATURES.md` records it (file encryption is
  Android-only, for example). Change only the platform that has it.

If you cannot tell whether the user meant one platform only, or whether a difference is on purpose, ask before
leaving the other platform out.

While working, compare how the other platform handles the same screen, flow or data: limits, defaults, wording,
error handling, validation, file formats, and what is kept or dropped on import and export. Fix a mismatch that
your change touches in the same pull request. Tell the user about every other mismatch you notice, even if you
leave it alone: name the behavior and what each platform does, and say whether it looks deliberate. Put the
same list in the pull request description. When a platform difference becomes deliberate, record it in
`docs/FEATURES.md`.

## Building the debug APK on the maintainer's Mac

Do not use `scripts/` to build it (`build-android-debug.sh`, `setup-release-env.sh` and the like use
Homebrew and install software). Install nothing: no Homebrew, no system JDK, no Android Studio, nothing
under `~/Library`. Run Gradle directly with a portable toolchain kept in one folder under `/tmp`, shared
with the maintainer's other Android projects:

```bash
T=/private/tmp/android-tools
export JAVA_HOME=$(echo $T/jdk-17*/Contents/Home) ANDROID_HOME=$T/android-sdk GRADLE_USER_HOME=$T/gradle-home
export GO=$T/go/bin/go GOPATH=$T/go-path GOCACHE=$T/go-cache GO_HOME=$T/go-home
cd android && ./gradlew --console=plain :app:testDebugUnitTest :app:assembleDebug :app:lintDebug
```

`/tmp` is cleared on reboot. If `$T` is missing, recreate it there and nowhere else:
- JDK 17: the Temurin tarball from
  `https://api.adoptium.net/v3/binary/latest/17/ga/mac/aarch64/jdk/hotspot/normal/eclipse`, extracted into `$T`.
- Android SDK: the macOS "command line tools only" zip from developer.android.com/studio, extracted to
  `$ANDROID_HOME/cmdline-tools/latest`, then
  `yes | $ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager --sdk_root=$ANDROID_HOME --licenses` and
  `sdkmanager --sdk_root=$ANDROID_HOME 'platform-tools' 'platforms;android-36' 'build-tools;36.0.0' "$(agelib/build-android.sh --ndk)"`.
- Go: the darwin-arm64 archive from `https://go.dev/dl/`, checked against the SHA-256 listed there and extracted into `$T` (it makes
  `$T/go`). `GOPATH`, `GOCACHE` and `GO_HOME` above keep its files out of the home folder. Go also keeps usage counters under
  `~/Library`, so when running it by hand, set `HOME` for it: `cd agelib && HOME=$GO_HOME $GO test ./...`.
- Gradle: the wrapper downloads it into `$GRADLE_USER_HOME` by itself. A half-wiped Gradle cache fails with
  "Could not read workspace metadata": delete `$GRADLE_USER_HOME/caches` and build again.

Do not set `ANDROID_USER_HOME`: the APK must be signed with `~/.android/debug.keystore`, the key the
phone's installed debug build has. Check that the package is `app.passvault.mobile.debug`
(`$ANDROID_HOME/build-tools/36.0.0/aapt2 dump badging android/app/build/outputs/apk/debug/app-debug.apk`).
Spurious "Unresolved reference" errors for functions in the same package mean a stale build: run `clean`.

After a successful build, copy the APK to `android/dist/PassVault-debug.apk`. Then publish it to the phone over
the LAN: when the gitignored `.env` sets `PASSVAULT_DEV_UPDATE_HOST` (see `.env.example`), the build has already
written `android/dist/dev-update/`. Run `scripts/serve-dev-update.sh`: it starts the server in the background and
returns, and does nothing if one is already running, because a running server picks up the new build by itself.
Never write the address from `.env`, or the secret in `~/.android/passvault-dev-update-secret`, into a committed
file, commit message or pull request.

## Releases

Releases come from `scripts/release-github.sh`, and Play bundles from `scripts/build-android-play.sh` (see
`docs/RELEASING.md`). Release signing comes only from the environment; never commit a keystore, password or signing
config. Settings specific to PassVault (app name, keys, permissions, release notes, device tests) are in
`scripts/release-settings.sh`.
