#!/usr/bin/env bash
# scripts/fitness/english-labels.sh: every label the UI tests mirror is an English string the app shows.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$ROOT/scripts/fitness/english-labels.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
failures=0

fail() {
  printf '  FAIL: %s\n' "$1"
  failures=$((failures + 1))
}

mkdir -p "$TMP/HealthTracker/Resources/en.lproj" "$TMP/HealthTrackerUITests/Support"
printf '%s\n' '"a" = "Delete";' '"b" = "30%";' >"$TMP/HealthTracker/Resources/en.lproj/Localizable.strings"
labels="$TMP/HealthTrackerUITests/Support/EnglishLabel.swift"

printf '%s\n' '// "Not a label"' 'static let a = "Delete"' 'static let b = "30%"' >"$labels"
out="$("$SCRIPT" "$TMP")" || fail "mirrored labels should pass: $out"

printf '%s\n' 'static let a = "Remove"' >"$labels"
out="$("$SCRIPT" "$TMP")" && fail "a label the app never shows should exit 1"
grep -q '"Remove"' <<<"$out" || fail "should name the stale label, got: $out"

rm "$labels"
out="$("$SCRIPT" "$TMP")" || fail "a tree without the UI tests should pass: $out"

out="$("$SCRIPT")" || fail "this repository should pass: $out"

[ "$failures" -eq 0 ]
