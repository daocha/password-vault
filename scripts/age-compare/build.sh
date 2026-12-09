#!/usr/bin/env bash
# Builds what AgeInteropTest and AgeCompareTest run against: the official age and age-keygen, and age-compare (main.go),
# which uses the official Go library. Needs Go, which checks every module against go.sum or its checksum database.
#
#   scripts/age-compare/build.sh DIRECTORY           the version pinned in go.mod
#   scripts/age-compare/build.sh DIRECTORY --latest  the newest release; go.mod is left alone
#
# Then run the tests with AGE_BIN_DIR=DIRECTORY (an absolute path) in the environment.
set -euo pipefail
[ $# -ge 1 ] && [ $# -le 2 ] || { sed -n '2,8p' "$0" >&2; exit 2; }
mkdir -p "$1"
out="$(cd "$1" && pwd)"
here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/age-compare.XXXXXX")"
trap 'rm -rf "$work"' EXIT
cp "$here/go.mod" "$here/go.sum" "$here/main.go" "$work/"
cd "$work"
case "${2:-}" in
  '') ;;
  --latest) go get filippo.io/age@latest; go mod tidy ;;
  *) printf 'build.sh: unknown option: %s\n' "$2" >&2; exit 2 ;;
esac
version="$(go list -m -f '{{.Version}}' filippo.io/age)"
GOBIN="$out" go install "filippo.io/age/cmd/age@$version" "filippo.io/age/cmd/age-keygen@$version"
go build -o "$out/age-compare" .
printf '%s\n' "$version" > "$out/VERSION"
printf 'Built the age %s tools in %s\n' "$version" "$out"
