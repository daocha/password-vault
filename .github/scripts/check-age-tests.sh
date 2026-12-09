#!/bin/sh
# A skipped test leaves the build green: require that every test comparing Age.kt with the official age tools ran and passed.
set -eu
results="$(dirname "$0")/../../android/app/build/test-results/testDebugUnitTest"
for class in AgeTest AgeInteropTest AgeCompareTest; do
  suite="$(grep -o '<testsuite [^>]*>' "$results/TEST-app.passvault.$class.xml")"
  echo "$suite"
  case "$suite" in *' tests="0"'*) echo "$class ran no tests" >&2; exit 1 ;; esac
  case "$suite" in *' skipped="0" failures="0" errors="0"'*) ;; *) echo "$class did not fully run" >&2; exit 1 ;; esac
done
