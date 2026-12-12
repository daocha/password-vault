#!/usr/bin/env bash
# Xcode builds a static archive for the active SDK and architectures. The iOS
# device archive also ships in the iPad app installed on Apple silicon Macs.
# macosx is used by the stand-alone bridge checks.
set -euo pipefail
die() { printf 'agelib: %s\n' "$*" >&2; exit 1; }
[ "$#" = 1 ] || die 'usage: build-apple.sh OUTPUT.a (set PLATFORM_NAME and ARCHS)'
case "$1" in /*) output="$1" ;; *) output="$PWD/$1" ;; esac
case "${PLATFORM_NAME:-}" in
  iphoneos) goos=ios; os="ios${IPHONEOS_DEPLOYMENT_TARGET:-17.0}"; suffix="" ;;
  iphonesimulator) goos=ios; os="ios${IPHONEOS_DEPLOYMENT_TARGET:-17.0}"; suffix=-simulator ;;
  macosx) goos=darwin; os="macos${MACOSX_DEPLOYMENT_TARGET:-13.0}"; suffix="" ;;
  *) die "Unsupported Apple SDK: ${PLATFORM_NAME:-unset}" ;;
esac
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
go="${GO:-$(command -v go || true)}"
[ -n "$go" ] && [ -x "$go" ] || die 'Go not found. Set GO to the Go command or put it on PATH.'
[ -z "${GO_HOME:-}" ] || { mkdir -p "$GO_HOME"; export HOME="$GO_HOME"; }
cd "$(dirname "$0")"
export GOFLAGS=-mod=readonly GOTOOLCHAIN="$(sed -n 's/^toolchain //p' go.mod)" GOWORK=off GOTELEMETRY=off
export GOOS="$goos" CGO_ENABLED=1 CC="xcrun --sdk $PLATFORM_NAME clang"
sdk="$(xcrun --sdk "$PLATFORM_NAME" --show-sdk-path)"
mkdir -p "$(dirname "$output")"
work="$(mktemp -d "$(dirname "$output")/age.XXXXXX")"
trap 'rm -rf "$work"' EXIT
slices=()
for arch in ${ARCHS:?Set ARCHS to the architectures being built}; do
  case "$arch" in
    arm64) export GOARCH=arm64 ;;
    x86_64) export GOARCH=amd64 ;;
    *) die "Unsupported Apple architecture: $arch" ;;
  esac
  export CGO_CFLAGS="-isysroot \"$sdk\" -target $arch-apple-$os$suffix"
  export CGO_LDFLAGS="$CGO_CFLAGS"
  "$go" build -trimpath -buildmode=c-archive -o "$work/$arch.a" ./apple
  slices+=("$work/$arch.a")
done
if [ "${#slices[@]}" = 1 ]; then
  mv "${slices[0]}" "$output"
else
  xcrun lipo -create "${slices[@]}" -output "$work/universal.a"
  mv "$work/universal.a" "$output"
fi
