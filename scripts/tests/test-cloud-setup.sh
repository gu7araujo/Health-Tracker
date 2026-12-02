#!/usr/bin/env bash
# Tests scripts/cloud-setup: it adds each third-party marketplace and installs every plugin
# .claude/settings.json enables from one, and a failed claude call warns but still exits 0.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
failures=0

fail() {
  printf '  FAIL: %s\n' "$1"
  failures=$((failures + 1))
}

# A fake claude on PATH: logs each call's arguments, and fails when FAKE_CLAUDE_FAIL matches them.
mkdir -p "$TMP/bin"
cat >"$TMP/bin/claude" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$FAKE_CLAUDE_LOG"
[ -z "${FAKE_CLAUDE_FAIL:-}" ] || [[ "$*" != *"$FAKE_CLAUDE_FAIL"* ]]
EOF
chmod +x "$TMP/bin/claude"

# run <log> [fail pattern]: runs the script from $TMP with the fake claude; prints stderr.
run() {
  { (cd "$TMP" && FAKE_CLAUDE_LOG="$1" FAKE_CLAUDE_FAIL="${2:-}" PATH="$TMP/bin:/usr/bin:/bin" \
    bash "$ROOT/scripts/cloud-setup" >/dev/null); } 2>&1
}

# Happy path: both marketplaces by their GitHub repo, then both plugins, exit 0, no warning.
err="$(run "$TMP/ok.log")"
code=$?
[ "$code" -eq 0 ] || fail "should exit 0, got $code"
[ -z "$err" ] || fail "should print no warning, got: $err"
for want in \
  "plugin marketplace add AvdLee/Swift-Concurrency-Agent-Skill" \
  "plugin marketplace add AvdLee/Swift-Testing-Agent-Skill" \
  "plugin install swift-concurrency@swift-concurrency-agent-skill" \
  "plugin install swift-testing-expert@swift-testing-agent-skill"; do
  grep -qxF "$want" "$TMP/ok.log" || fail "should run: claude $want"
done

# Drift: the installed plugins are exactly the ones settings.json enables from a third-party
# marketplace (claude-plugins-official is registered in a cloud session already).
installed="$(awk '$2 == "install" { print $3 }' "$TMP/ok.log" | sort)"
enabled="$(jq -r '.enabledPlugins | to_entries[] | select(.value == true) | .key
  | select(endswith("@claude-plugins-official") | not)' "$ROOT/.claude/settings.json" | sort)"
[ "$installed" = "$enabled" ] ||
  fail "installed plugins should match settings.json's enabled third-party plugins; installed: $installed; enabled: $enabled"

# A failed call warns and goes on, so the cloud session still starts (a non-zero setup script
# stops it); the other plugin is still installed.
err="$(run "$TMP/fail.log" "swift-concurrency@")"
code=$?
[ "$code" -eq 0 ] || fail "a failed install should still exit 0, got $code"
[[ "$err" == *"swift-concurrency@swift-concurrency-agent-skill"* ]] ||
  fail "a failed install should name the plugin in a warning, got: $err"
grep -qxF "plugin install swift-testing-expert@swift-testing-agent-skill" "$TMP/fail.log" ||
  fail "a failed install should not stop the next one"

# Without claude on PATH: a warning, exit 0.
err="$({ (cd "$TMP" && PATH="/usr/bin:/bin" bash "$ROOT/scripts/cloud-setup" >/dev/null); } 2>&1)"
code=$?
[ "$code" -eq 0 ] || fail "without claude should still exit 0, got $code"
[[ "$err" == *"claude"* ]] || fail "without claude should warn, got: $err"

[ "$failures" -eq 0 ]
