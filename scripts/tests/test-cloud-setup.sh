#!/usr/bin/env bash
# Tests scripts/cloud-setup: it adds each third-party marketplace and installs every plugin
# .claude/settings.json enables but swift-lsp, each plugin's marketplace is in its list, a failed
# claude call warns but still exits 0, and pasted into a longer setup script it leaves the rest of
# that script running.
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
# Like the real one, it refuses `plugin install X@Y` unless marketplace Y was added. A marketplace's
# name is the `name` in its repo's .claude-plugin/marketplace.json, so the case below maps each repo
# to it; adding an unknown repo fails, so a new marketplace needs its line there.
# Only bash and this fake are on PATH, so it uses builtins: an added name is a marker file by its log.
mkdir -p "$TMP/bin"
cat >"$TMP/bin/claude" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$FAKE_CLAUDE_LOG"
[ -z "${FAKE_CLAUDE_FAIL:-}" ] || [[ "$*" != *"$FAKE_CLAUDE_FAIL"* ]] || exit 1
case "$*" in
  "plugin marketplace add "*)
    case "$4" in
      AvdLee/Swift-Concurrency-Agent-Skill) name=swift-concurrency-agent-skill ;;
      AvdLee/Swift-Testing-Agent-Skill) name=swift-testing-agent-skill ;;
      *) exit 1 ;;
    esac
    : >"$FAKE_CLAUDE_LOG.marketplace.$name" ;;
  "plugin install "*@*) [ -e "$FAKE_CLAUDE_LOG.marketplace.${3#*@}" ] ;;
esac
EOF
chmod +x "$TMP/bin/claude"
ln -s "$BASH" "$TMP/bin/bash"

# run <log> [fail pattern]: runs the script from $TMP with the fake claude; prints stderr.
run() {
  { (cd "$TMP" && FAKE_CLAUDE_LOG="$1" FAKE_CLAUDE_FAIL="${2:-}" PATH="$TMP/bin" \
    "$BASH" "$ROOT/scripts/cloud-setup" >/dev/null); } 2>&1
}

# Happy path: both marketplaces by their GitHub repo, then both plugins, exit 0, no warning.
# (Nothing on PATH but the fake claude and a bash, so a real claude is never run.)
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
# An install needs its marketplace, so every add comes before the first install.
awk '$2 == "install" { seen = 1 } $2 == "marketplace" && seen { bad = 1 } END { exit bad }' "$TMP/ok.log" ||
  fail "should add every marketplace before installing a plugin"

# Drift: the installed plugins are exactly the ones settings.json enables, except swift-lsp,
# which needs Xcode, so a cloud session goes without it.
installed="$(awk '$2 == "install" { print $3 }' "$TMP/ok.log" | sort)"
enabled="$(jq -r '.enabledPlugins | to_entries[] | select(.value == true) | .key
  | select(. != "swift-lsp@claude-plugins-official")' "$ROOT/.claude/settings.json" | sort)"
[ "$installed" = "$enabled" ] ||
  fail "installed plugins should match settings.json's enabled plugins but swift-lsp; installed: $installed; enabled: $enabled"

# A failed call warns and goes on, so the cloud session still starts (a non-zero setup script
# stops it); the other plugin is still installed.
err="$(run "$TMP/fail.log" "swift-concurrency@")"
code=$?
[ "$code" -eq 0 ] || fail "a failed install should still exit 0, got $code"
[[ "$err" == *"swift-concurrency@swift-concurrency-agent-skill"* ]] ||
  fail "a failed install should name the plugin in a warning, got: $err"
grep -qxF "plugin install swift-testing-expert@swift-testing-agent-skill" "$TMP/fail.log" ||
  fail "a failed install should not stop the next one"

# A failed marketplace add warns the same way, and the installs still run.
err="$(run "$TMP/fail-add.log" "AvdLee/Swift-Concurrency-Agent-Skill")"
code=$?
[ "$code" -eq 0 ] || fail "a failed marketplace add should still exit 0, got $code"
[[ "$err" == *"AvdLee/Swift-Concurrency-Agent-Skill"* ]] ||
  fail "a failed marketplace add should name the repo in a warning, got: $err"
[ "$(grep -c '^plugin install ' "$TMP/fail-add.log")" -eq 2 ] ||
  fail "a failed marketplace add should not stop the installs"

# A plugin whose marketplace is missing from marketplaces fails to install: here a copy of the
# script without the swift-concurrency repo warns for that plugin and still installs the other.
sed 's|(AvdLee/Swift-Concurrency-Agent-Skill |(|' "$ROOT/scripts/cloud-setup" >"$TMP/no-marketplace"
grep -q 'AvdLee/Swift-Concurrency-Agent-Skill' "$TMP/no-marketplace" &&
  fail "the copy should drop the swift-concurrency marketplace"
err="$({ (cd "$TMP" && FAKE_CLAUDE_LOG="$TMP/no-marketplace.log" PATH="$TMP/bin" \
  "$BASH" "$TMP/no-marketplace" >/dev/null); } 2>&1)"
[[ "$err" == *"could not install plugin swift-concurrency@swift-concurrency-agent-skill"* ]] ||
  fail "a plugin without its marketplace should fail to install, got: $err"
[[ "$err" != *"swift-testing-expert"* ]] ||
  fail "a plugin with its marketplace should still install, got: $err"

# Without claude on PATH (an empty dir, so no claude anywhere is found): the script's own warning, exit 0.
mkdir -p "$TMP/empty"
err="$({ (cd "$TMP" && PATH="$TMP/empty" "$BASH" "$ROOT/scripts/cloud-setup" >/dev/null); } 2>&1)"
code=$?
[ "$code" -eq 0 ] || fail "without claude should still exit 0, got $code"
[[ "$err" == *"claude is not on PATH"* ]] || fail "without claude should warn that it is not on PATH, got: $err"

# Pasted into a longer setup script, with and without claude: the lines after it still run and its
# shell options stay inside it; with claude it still installs. The child shell first clears
# this test's own set -uo pipefail, which an exported SHELLOPTS would carry into it.
run_pasted() {
  (cd "$TMP" && FAKE_CLAUDE_LOG="$TMP/paste.log" PATH="$1" "$BASH" -c \
    'set +uo pipefail; source "$1" 2>/dev/null >/dev/null; [[ $- == *u* ]] && echo "set -u leaked"
     shopt -qo pipefail && echo "pipefail leaked"; echo after' _ "$ROOT/scripts/cloud-setup")
}
for path in "$TMP/bin" "$TMP/empty"; do
  after="$(run_pasted "$path")"
  [ "$after" = "after" ] || fail "pasted with PATH=$path, it should let the rest of the setup script run, got: $after"
done
[ "$(grep -c '^plugin install ' "$TMP/paste.log")" -eq 2 ] || fail "pasted, it should still install both plugins"

[ "$failures" -eq 0 ]
