#!/usr/bin/env bash
# Every string literal in the UI tests' EnglishLabel must be a value in en.lproj/Localizable.strings:
# the tests select alert buttons and picker options by the English text the app shows.
#
# Usage: english-labels.sh [repo-root]
# Prints one line per label the app never shows; exits 1 if any.
set -euo pipefail

REPO="${1:-$(cd "$(dirname "$0")/../.." && pwd)}"
STRINGS=HealthTracker/Resources/en.lproj/Localizable.strings
MIRROR=HealthTrackerUITests/Support/EnglishLabel.swift
[ -f "$REPO/$MIRROR" ] || exit 0

awk -v strings="$STRINGS" -v mirror="$MIRROR" '
  FILENAME == ARGV[1] { if (match($0, /= *".*" *;/)) { v = substr($0, RSTART, RLENGTH); sub(/^= *"/, "", v); sub(/" *;$/, "", v); shown[v] = 1 }; next }
  { sub(/\/\/.*/, "") }
  match($0, /"[^"]*"/) {
    label = substr($0, RSTART + 1, RLENGTH - 2)
    if (!(label in shown)) { printf "english-labels: %s:%d: \"%s\" is not a value in %s\n", mirror, FNR, label, strings; bad = 1 }
  }
  END { exit bad }
' "$REPO/$STRINGS" "$REPO/$MIRROR"
