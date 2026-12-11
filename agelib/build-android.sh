#!/usr/bin/env bash
# Builds agelib as an Android library with gomobile, Go's own tool for this. Gradle runs it (:app:buildAgeLibrary).
#
#   agelib/build-android.sh OUTPUT.aar
#   agelib/build-android.sh --ndk       name the NDK package it needs, for sdkmanager
#
# Needs Go (any version since 1.21: it fetches the one go.mod names), JAVA_HOME, and in ANDROID_HOME a platform and the NDK below,
# which it installs by itself only in CI. The Go toolchain is checked against Go's checksum database, and every module that ends up in
# the library against go.sum.
# GO_HOME, when set, is the home folder Go sees: it keeps settings and usage counters there (on a Mac in ~/Library), which no other
# setting moves. Set GOPATH and GOCACHE as well, or the downloads go there too.
set -euo pipefail
ndk_version=28.2.13676358
min_sdk=30
die() { printf 'agelib: %s\n' "$*" >&2; exit 1; }
[ $# = 1 ] || die 'usage: agelib/build-android.sh OUTPUT.aar'
[ "$1" != --ndk ] || { printf 'ndk;%s\n' "$ndk_version"; exit 0; }
case "$1" in /*) out="$1" ;; *) out="$PWD/$1" ;; esac
[ -n "${ANDROID_HOME:-}" ] || die 'set ANDROID_HOME.'
[ -n "${JAVA_HOME:-}" ] || die 'set JAVA_HOME.'
# GO names a Go that is not on the PATH. Android Studio and Gradle daemons often run with a short PATH.
go="${GO:-$(command -v go || true)}"
[ -n "$go" ] && [ -x "$go" ] || die 'Go not found. Install it (https://go.dev/dl) or set GO to its go command.'
[ -z "${GO_HOME:-}" ] || { mkdir -p "$GO_HOME"; export HOME="$GO_HOME"; }
export ANDROID_NDK_HOME="$ANDROID_HOME/ndk/$ndk_version"
if [ ! -d "$ANDROID_NDK_HOME" ] && [ "${CI:-}" = true ]; then
  for sdkmanager in "$ANDROID_HOME"/cmdline-tools/*/bin/sdkmanager; do
    [ ! -x "$sdkmanager" ] || { "$sdkmanager" "ndk;$ndk_version" >/dev/null; break; }
  done
fi
[ -d "$ANDROID_NDK_HOME" ] || die "NDK $ndk_version not found. Run: sdkmanager 'ndk;$ndk_version'"

# Go records the folder it built in, even with -trimpath: build in a copy under /tmp, so no release names the builder's home.
work="$(mktemp -d /tmp/agelib.XXXXXX)"
trap 'cd /; rm -rf "$work"' EXIT
mkdir "$work/agelib"
cp "$(dirname "$0")"/{go.mod,go.sum,agelib.go} "$work/agelib/"
cd "$work/agelib"
toolchain="$(sed -n 's/^toolchain //p' go.mod)"
[ -n "$toolchain" ] || die 'go.mod names no toolchain.'
export GOFLAGS=-mod=readonly GOTOOLCHAIN="$toolchain" GOWORK=off
# gomobile runs gobind, go, javac and jar from the PATH.
"$go" build -o "$work/bin/" golang.org/x/mobile/cmd/gomobile golang.org/x/mobile/cmd/gobind
export PATH="$work/bin:$(dirname "$go"):$JAVA_HOME/bin:$PATH"
# Its own package name: the library's shrinker rules keep everything under it, which must not be the whole app. Pages of 16 KB are
# required by Google Play.
gomobile bind -target=android -androidapi "$min_sdk" -javapkg=app.passvault.golang -trimpath \
  -ldflags="-s -w -extldflags=-Wl,-z,max-page-size=16384" -o "$work/agelib.aar" .

# gomobile builds in a module of its own and picks versions there, without go.sum. Read what each library was really built from, and
# accept only the modules go.sum names, by version and checksum.
(cd "$work" && "$JAVA_HOME/bin/jar" xf agelib.aar jni)
for abi in arm64-v8a armeabi-v7a x86 x86_64; do
  library="$work/jni/$abi/libgojni.so"
  [ -f "$library" ] || die "no library for $abi."
  built="$("$go" version -m "$library")"
  case "$built" in *": $toolchain"*) ;; *) die "$abi was not built with $toolchain." ;; esac
  modules="$(printf '%s\n' "$built" | awk '$1 == "dep" && $2 != "passvault/agelib" { print $2, $3, $4 }')"
  case "$modules" in *'filippo.io/age '*) ;; *) die "cannot tell what $abi was built from." ;; esac
  while IFS= read -r module; do
    grep -qxF "$module" go.sum || die "$abi contains $module, which is not in go.sum. Set that version in go.mod: go get MODULE@VERSION && go mod tidy."
  done <<< "$modules"
done
mkdir -p "$(dirname "$out")"
mv "$work/agelib.aar" "$out"
