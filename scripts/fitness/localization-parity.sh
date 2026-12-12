#!/usr/bin/env bash
# Every *.strings file in HealthTracker/Resources/en.lproj must exist in pt-BR.lproj with the identical
# key set, and vice versa (Presentation rule: "the two files stay in sync"). For each key in both, the
# pt-BR value must take the same printf format arguments as the en one: the same type per argument
# number, whatever their order in the text (%1$@ ... %2$d matches %2$d ... %1$@). Types must match as
# written (%d and %ld differ); width, precision and flags are not compared. "%%", "%-50%" and the like
# are literal text, and so is "% d" in a value with no other placeholder ("30% de"). `*` widths and
# ${...} App Shortcut tokens are not checked.
#
# Usage: localization-parity.sh [repo-root]
# Prints one line per missing file or key and per placeholder mismatch; exits 1 if any.
set -euo pipefail

REPO="${1:-$(cd "$(dirname "$0")/../.." && pwd)}"
RES=HealthTracker/Resources
LOCALES=(en pt-BR)
export LC_ALL=C

# entries <file>: `key<TAB>value` for every `"key" = "value";` entry, skipping /* */ and // comments.
# The key and value are the first two string literals of each statement (`"key";` alone means the
# value is the key); escapes (\") stay as written, and a raw newline or tab in either is written \n, \t.
entries() {
  awk '
    {
      line = $0 "\n"
      for (i = 1; i <= length(line); i++) {
        c = substr(line, i, 1); next2 = substr(line, i, 2)
        if (state == "block") { if (next2 == "*/") { state = ""; i++ }; continue }
        if (state == "line") { if (c == "\n") state = ""; continue }
        if (state == "string") {
          if (c == "\\") { text = text substr(line, i, 2); i++ }
          else if (c == "\n") text = text "\\n"
          else if (c == "\t") text = text "\\t"
          else if (c == "\"") {
            state = ""; literals++
            if (literals == 1) key = text
            else if (literals == 2) print key "\t" text
          }
          else text = text c
          continue
        }
        if (next2 == "/*") { state = "block"; i++ }
        else if (next2 == "//") { state = "line"; i++ }
        else if (c == "\"") { state = "string"; text = "" }
        else if (c == ";") { if (literals == 1) print key "\t" key; literals = 0 }
      }
    }
    END { if (literals == 1) print key "\t" key }
  ' "$1"
}

# placeholders: reads `key<TAB>value` lines, prints `key<TAB>signature`, the signature listing each
# format argument by number with its type: "%dh%@" and "%2$@%1$d" both give "%1$d %2$@".
placeholders() {
  awk -F '\t' '
    # signature(value, flags): the arguments of value, reading flags as the printf flag characters.
    function signature(value, flags,    spec, n, next_arg, max, types, result) {
      next_arg = 0; max = 0; split("", types)
      while (match(value, "%[0-9]*[$]?[" flags "]*[0-9]*([.][0-9]*)?(hh|h|ll|l|q|L|z|t|j)?[@dDiuUxXoOfFeEgGaAcCsSp%]")) {
        spec = substr(value, RSTART + 1, RLENGTH - 1)
        value = substr(value, RSTART + RLENGTH)
        if (spec ~ /%$/) continue
        if (match(spec, /^[0-9]+[$]/)) { n = substr(spec, 1, RLENGTH - 1) + 0; spec = substr(spec, RLENGTH + 1) }
        else n = ++next_arg
        sub(/^[-+#0 ]*[0-9]*([.][0-9]*)?/, "", spec)
        types[n] = spec
        if (n > max) max = n
      }
      result = ""
      for (n = 1; n <= max; n++) result = result (n > 1 ? " " : "") "%" n "$" types[n]
      return result
    }
    {
      # A space flag counts only beside other placeholders, so "30% de" stays literal text.
      result = signature($2, "-+#0")
      if (result != "") result = signature($2, "-+#0 ")
      print $1 "\t" result
    }
  '
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
violations=0

report() {
  printf 'localization-parity: %s\n' "$1"
  violations=$((violations + 1))
}

files="$(for locale in "${LOCALES[@]}"; do
  for path in "$REPO/$RES/$locale.lproj"/*.strings; do
    if [ -e "$path" ]; then basename "$path"; fi
  done
done | sort -u)"

while IFS= read -r name; do
  [ -n "$name" ] || continue
  for locale in "${LOCALES[@]}"; do
    if [ -f "$REPO/$RES/$locale.lproj/$name" ]; then
      entries "$REPO/$RES/$locale.lproj/$name" >"$TMP/$locale.entries"
      cut -f 1 "$TMP/$locale.entries" | sort -u >"$TMP/$locale"
      placeholders <"$TMP/$locale.entries" >"$TMP/$locale.placeholders"
    else
      rm -f "$TMP/$locale"
    fi
  done
  for locale in "${LOCALES[@]}"; do
    for other in "${LOCALES[@]}"; do
      [ "$other" != "$locale" ] || continue
      # Report against the locale that lacks the file or key.
      [ -f "$TMP/$other" ] || continue
      if [ ! -f "$TMP/$locale" ]; then
        report "$RES/$locale.lproj/$name: missing file (present in $other.lproj)"
        continue
      fi
      while IFS= read -r key; do
        report "$RES/$locale.lproj/$name: missing key \"$key\" (present in $other.lproj)"
      done < <(comm -13 "$TMP/$locale" "$TMP/$other")
    done
  done
  # Report placeholder mismatches against each translation, compared with the en table.
  [ -f "$TMP/${LOCALES[0]}" ] || continue
  for locale in "${LOCALES[@]:1}"; do
    [ -f "$TMP/$locale" ] || continue
    while IFS= read -r mismatch; do
      report "$RES/$locale.lproj/$name: $mismatch"
    done < <(awk -F '\t' -v base_locale="${LOCALES[0]}" '
      NR == FNR { base[$1] = $2; next }
      ($1 in base) && base[$1] != $2 {
        printf "\"%s\" placeholders \"%s\" differ from %s.lproj \"%s\"\n", $1, $2, base_locale, base[$1]
      }
    ' "$TMP/${LOCALES[0]}.placeholders" "$TMP/$locale.placeholders")
  done
done <<<"$files"

[ "$violations" -eq 0 ]
