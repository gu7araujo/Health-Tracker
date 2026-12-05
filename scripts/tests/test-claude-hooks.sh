#!/usr/bin/env bash
# Tests the Claude Code hooks in .claude/hooks (format-swift.sh,
# bootstrap-check.sh, swift-bash-edits.sh, gate-reminder.sh) and their wiring in .claude/settings.json, by feeding each
# hook JSON for files in a temp dir. Set TEST_TMPDIR to choose where.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HOOK="$ROOT/.claude/hooks/format-swift.sh"
FIXTURES="$ROOT/scripts/tests/fixtures/hooks"
WORK="$(mktemp -d "${TEST_TMPDIR:-${TMPDIR:-/tmp}}/test-claude-hooks.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
failures=0
# Inside a git hook or `rebase --exec`, these would point the hook's checkout lookup at this repo.
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE

fail() {
  printf '  FAIL: %s\n' "$1"
  failures=$((failures + 1))
}

# run_hook <file path> -> sets out (stderr), code
run_hook() {
  out="$(jq -n --arg path "$1" '{hook_event_name: "PostToolUse", tool_name: "Edit", tool_input: {file_path: $path}}' |
    "$HOOK" 2>&1 >/dev/null)"
  code=$?
}

# A formatted, violation-free file: silent success.
cp "$FIXTURES/Formatted.swift.fixture" "$WORK/Clean.swift"
run_hook "$WORK/Clean.swift"
[ "$code" -eq 0 ] || fail "clean file should exit 0 (got $code): $out"
[ -z "$out" ] || fail "clean file should print nothing: $out"

# An unformatted file is rewritten in place.
cp "$FIXTURES/Unformatted.swift.fixture" "$WORK/Greeter.swift"
run_hook "$WORK/Greeter.swift"
[ "$code" -eq 0 ] || fail "unformatted file should exit 0 (got $code): $out"
diff -q "$WORK/Greeter.swift" "$FIXTURES/Formatted.swift.fixture" >/dev/null || fail "unformatted file was not formatted"

# A lint violation is reported on stderr with exit 2, so the agent sees it.
cp "$FIXTURES/LintViolation.swift.fixture" "$WORK/Caster.swift"
run_hook "$WORK/Caster.swift"
[ "$code" -eq 2 ] || fail "violating file should exit 2 (got $code)"
[[ "$out" == *force_cast* ]] || fail "violation should be printed to stderr: $out"

# A non-Swift file is left alone.
cp "$FIXTURES/Unformatted.swift.fixture" "$WORK/notes.txt"
run_hook "$WORK/notes.txt"
[ "$code" -eq 0 ] || fail "non-swift file should exit 0 (got $code)"
diff -q "$WORK/notes.txt" "$FIXTURES/Unformatted.swift.fixture" >/dev/null || fail "non-swift file was modified"

# A Swift path that no longer exists (e.g. deleted) is skipped.
run_hook "$WORK/Missing.swift"
[ "$code" -eq 0 ] || fail "missing file should exit 0 (got $code): $out"

# .claude/settings.json wires the hook to every tool that writes a file, the Xcode MCP's included.
SETTINGS="$ROOT/.claude/settings.json"
matcher="$(jq -r '.hooks.PostToolUse[0].matcher' "$SETTINGS")"
for tool in Edit Write MultiEdit mcp__xcode__XcodeWrite mcp__xcode__XcodeUpdate; do
  [[ "$tool" =~ ^($matcher)$ ]] || fail "the PostToolUse matcher should match $tool: $matcher"
done

# The wired command is a silent no-op in a checkout without the hook script (a worktree branched
# before it existed), and still reports a violation where the script exists.
hook_command="$(jq -r '.hooks.PostToolUse[0].hooks[0].command' "$SETTINGS")"
mkdir -p "$WORK/no-hook"
out="$(CLAUDE_PROJECT_DIR="$WORK/no-hook" bash -c "$hook_command" 2>&1 </dev/null)"
code=$?
[ "$code" -eq 0 ] || fail "a missing hook script should exit 0 (got $code): $out"
[ -z "$out" ] || fail "a missing hook script should print nothing: $out"
out="$(jq -n --arg path "$WORK/Caster.swift" '{tool_input: {file_path: $path}}' |
  CLAUDE_PROJECT_DIR="$ROOT" bash -c "$hook_command" 2>&1 >/dev/null)"
code=$?
[ "$code" -eq 2 ] || fail "the wired command should keep the hook's exit 2 (got $code): $out"

# Every MCP server the allowlist names is defined in .mcp.json, and xcodebuild needs an approval.
while IFS= read -r server; do
  jq -e --arg server "${server#mcp__}" '.mcpServers | has($server)' "$ROOT/.mcp.json" >/dev/null ||
    fail "allowlist entry $server names no server in .mcp.json"
done < <(jq -r '.permissions.allow[] | select(startswith("mcp__"))' "$SETTINGS")
jq -e '.permissions.allow | any(startswith("Bash(xcodebuild"))' "$SETTINGS" >/dev/null &&
  fail "xcodebuild should not be allowlisted"

# denied <command>: a deny rule's Bash(...) pattern, read as a glob, matches the command.
denied() {
  local rule
  while IFS= read -r rule; do
    # shellcheck disable=SC2053 # the rule is a glob on purpose
    [[ "$1" == $rule ]] && return 0
  done < <(jq -r '.permissions.deny[] | select(startswith("Bash(")) | .[5:-1]' "$SETTINGS")
  return 1
}
# A flag before --hard (git reset -q --hard) once slipped past the deny list.
for command in "git reset --hard origin/x" "git reset -q --hard origin/x" "git reset --hard" \
  "git -C /p reset --hard" "git -C /p reset -q --hard HEAD"; do
  denied "$command" || fail "settings.json should deny: $command"
done
# A flag or remote before --force, --no-verify or -f, or a +refspec, once slipped past too.
for command in "git push --force" "git push --no-verify" "git push origin --force" "git push -u origin --force-with-lease" "git push origin +feat/x" \
  "git push origin --no-verify" "git push -f origin x" "git push origin -f"; do
  denied "$command" || fail "settings.json should deny: $command"
done
for command in "git reset --soft HEAD~1" "git reset HEAD x.swift" "git push -u origin feat/x" \
  "git push --follow-tags origin feat/x"; do
  denied "$command" && fail "settings.json should allow: $command"
done

# The hook must never pass silently when its tools can't run.
# bin/ holds jq plus the tool stubs; PATH keeps only system dirs besides it. Runs a copy of the hook
# in a temp repo, so this checkout's own build/tools/bin stays out of the lookup.
mkdir -p "$WORK/repo/.claude/hooks" "$WORK/repo/scripts/lib"
cp "$HOOK" "$WORK/repo/.claude/hooks/"
cp "$ROOT/scripts/lib/tools-path.sh" "$WORK/repo/scripts/lib/"
HOOK="$WORK/repo/.claude/hooks/format-swift.sh"
mkdir -p "$WORK/bin"
ln -s "$(command -v jq)" "$WORK/bin/jq"
ln -s "$(command -v swiftformat)" "$WORK/bin/swiftformat"
cp "$FIXTURES/Formatted.swift.fixture" "$WORK/Tool.swift"

# SwiftLint missing.
out="$(jq -n --arg path "$WORK/Tool.swift" '{tool_input: {file_path: $path}}' | PATH="$WORK/bin:/usr/bin:/bin" "$HOOK" 2>&1 >/dev/null)"
code=$?
[ "$code" -eq 2 ] || fail "missing swiftlint should exit 2 (got $code): $out"
[[ "$out" == *swiftlint* ]] || fail "missing swiftlint should be reported: $out"

# SwiftLint crashing with no violations on stdout.
printf '#!/bin/sh\necho "fatal: could not load config" >&2\nexit 1\n' >"$WORK/bin/swiftlint"
chmod +x "$WORK/bin/swiftlint"
out="$(jq -n --arg path "$WORK/Tool.swift" '{tool_input: {file_path: $path}}' | PATH="$WORK/bin:/usr/bin:/bin" "$HOOK" 2>&1 >/dev/null)"
code=$?
[ "$code" -eq 2 ] || fail "crashing swiftlint should exit 2 (got $code): $out"
[[ "$out" == *"could not load config"* ]] || fail "swiftlint's error should be shown: $out"

# SwiftFormat failing.
rm "$WORK/bin/swiftformat"
printf '#!/bin/sh\necho "error: unsupported option" >&2\nexit 70\n' >"$WORK/bin/swiftformat"
chmod +x "$WORK/bin/swiftformat"
out="$(jq -n --arg path "$WORK/Tool.swift" '{tool_input: {file_path: $path}}' | PATH="$WORK/bin:/usr/bin:/bin" "$HOOK" 2>&1 >/dev/null)"
code=$?
[ "$code" -eq 2 ] || fail "failing swiftformat should exit 2 (got $code): $out"
[[ "$out" == *"unsupported option"* ]] || fail "swiftformat's error should be shown: $out"

# The pinned tools in the repo's build/tools/bin run before a different swiftformat/swiftlint
# earlier on PATH.
mkdir -p "$WORK/repo/build/tools/bin" "$WORK/path-bin"
ln -s "$(command -v jq)" "$WORK/path-bin/jq"
for tool in swiftformat swiftlint; do
  printf '#!/bin/sh\ntouch "%s"\nexit 1\n' "$WORK/path-$tool-ran" >"$WORK/path-bin/$tool"
  printf '#!/bin/sh\ntouch "%s"\n' "$WORK/pinned-$tool-ran" >"$WORK/repo/build/tools/bin/$tool"
done
chmod +x "$WORK/path-bin"/* "$WORK/repo/build/tools/bin"/*
out="$(jq -n --arg path "$WORK/Tool.swift" '{tool_input: {file_path: $path}}' |
  PATH="$WORK/path-bin:/usr/bin:/bin" "$HOOK" 2>&1 >/dev/null)"
code=$?
[ "$code" -eq 0 ] || fail "pinned tools should pass the clean file (got $code): $out"
[ ! -e "$WORK/path-swiftformat-ran" ] || fail "swiftformat from PATH ran"
[ ! -e "$WORK/path-swiftlint-ran" ] || fail "swiftlint from PATH ran"
[ -e "$WORK/pinned-swiftformat-ran" ] || fail "build/tools/bin/swiftformat not run"
[ -e "$WORK/pinned-swiftlint-ran" ] || fail "build/tools/bin/swiftlint not run"

# The Xcode MCP write tools pass `filePath`, a project-structure path: the project's name, then
# the path inside the checkout. The checkout is the one the session works in (`cwd`), which in a
# worktree is not the hook's own.
for tool in swiftformat swiftlint; do
  printf '#!/bin/sh\nprintf "%%s\\n" "$*" >"%s"\n' "$WORK/pinned-$tool-ran" >"$WORK/repo/build/tools/bin/$tool"
done
mkdir -p "$WORK/repo/Sources" "$WORK/worktree/Sources/Deep"
git -C "$WORK/worktree" init -q
cp "$FIXTURES/Formatted.swift.fixture" "$WORK/repo/Sources/Rel.swift"
cp "$FIXTURES/Formatted.swift.fixture" "$WORK/worktree/Sources/Rel.swift"
worktree="$(cd "$WORK/worktree" && pwd -P)"

# run_xcode_hook <tool_input JSON> <cwd> -> sets out, code; the stubs record their arguments.
# GIT_CEILING_DIRECTORIES keeps a repo that holds the temp dir out of the checkout lookup.
run_xcode_hook() {
  rm -f "$WORK/pinned-swiftformat-ran" "$WORK/pinned-swiftlint-ran"
  out="$(jq -n --argjson input "$1" --arg cwd "$2" '{tool_name: "mcp__xcode__XcodeUpdate", cwd: $cwd, tool_input: $input}' |
    GIT_CEILING_DIRECTORIES="$WORK" PATH="$WORK/path-bin:/usr/bin:/bin" "$HOOK" 2>&1 >/dev/null)"
  code=$?
}

run_xcode_hook '{"filePath": "Proj/Sources/Rel.swift"}' "$WORK/worktree/Sources/Deep"
[ "$code" -eq 0 ] || fail "an Xcode MCP write should exit 0 (got $code): $out"
for tool in swiftformat swiftlint; do
  grep -qF -- "$worktree/Sources/Rel.swift" "$WORK/pinned-$tool-ran" 2>/dev/null ||
    fail "$tool should run on the session checkout's file: $(cat "$WORK/pinned-$tool-ran" 2>/dev/null)"
done

# An opaque `workspaceIdentifier` says nothing about the checkout, so `cwd` still decides.
run_xcode_hook '{"filePath": "Proj/Sources/Rel.swift", "workspaceIdentifier": "workspace-abc"}' "$WORK/worktree"
grep -qF -- "$worktree/Sources/Rel.swift" "$WORK/pinned-swiftformat-ran" 2>/dev/null ||
  fail "an opaque workspaceIdentifier should fall back to cwd: $(cat "$WORK/pinned-swiftformat-ran" 2>/dev/null)"

# A cwd outside any checkout leaves nothing to resolve against.
mkdir -p "$WORK/no-repo"
run_xcode_hook '{"filePath": "Proj/Sources/Rel.swift"}' "$WORK/no-repo"
[ "$code" -eq 0 ] || fail "a cwd outside a checkout should exit 0 (got $code): $out"
[ ! -e "$WORK/pinned-swiftformat-ran" ] || fail "a cwd outside a checkout should format nothing"

# An absolute `workspaceIdentifier` names the checkout itself, whatever the session's cwd.
run_xcode_hook "$(jq -n --arg ws "$worktree/Proj.xcodeproj" '{filePath: "Proj/Sources/Rel.swift", workspaceIdentifier: $ws}')" "$WORK/repo"
grep -qF -- "$worktree/Sources/Rel.swift" "$WORK/pinned-swiftformat-ran" 2>/dev/null ||
  fail "an absolute workspaceIdentifier should pick the checkout: $(cat "$WORK/pinned-swiftformat-ran" 2>/dev/null)"

# A path that names no file in that checkout is skipped, even if the hook's own checkout has one.
rm "$WORK/worktree/Sources/Rel.swift"
run_xcode_hook '{"filePath": "Proj/Sources/Rel.swift"}' "$WORK/worktree"
[ "$code" -eq 0 ] || fail "an unresolvable Xcode path should exit 0 (got $code): $out"
[ ! -e "$WORK/pinned-swiftformat-ran" ] || fail "an unresolvable Xcode path formatted another checkout's file"

# Without scripts/lib/tools-path.sh the pinned tools can't be looked up: exit 2, even though
# passing tools are on PATH.
rm "$WORK/repo/scripts/lib/tools-path.sh"
for tool in swiftformat swiftlint; do
  printf '#!/bin/sh\n' >"$WORK/path-bin/$tool"
done
out="$(jq -n --arg path "$WORK/Tool.swift" '{tool_input: {file_path: $path}}' |
  PATH="$WORK/path-bin:/usr/bin:/bin" "$HOOK" 2>&1 >/dev/null)"
code=$?
[ "$code" -eq 2 ] || fail "a missing tools-path helper should exit 2 (got $code): $out"
[[ "$out" == *tools-path.sh* ]] || fail "the missing helper should be reported: $out"

# --- Session hooks ---
HOOKS="$ROOT/.claude/hooks"
export TMPDIR="$WORK/hook-tmp"
mkdir -p "$TMPDIR"

# context <hook> <input JSON> -> sets out (the additionalContext, or stdout when not JSON), code
context() {
  local raw
  raw="$("$HOOKS/$1" <<<"$2" 2>&1)"
  code=$?
  out="$(jq -r '.hookSpecificOutput.additionalContext // empty' <<<"$raw" 2>/dev/null || printf '%s' "$raw")"
}

# hook_wired <event> <hook script> <tool name>: settings.json runs the script on that event for that tool.
hook_wired() {
  jq -e --arg event "$1" --arg script "$2" --arg tool "$3" \
    '.hooks[$event] // [] | any((.matcher // ".*") as $m | (.hooks | any(.command | contains($script))) and ($tool | test("^(" + $m + ")$")))' \
    "$SETTINGS" >/dev/null || fail "settings.json should run $2 on $1 for $3"
}

# deny <hook> <input JSON> -> sets out (the permission decision and reason, or the raw output), code
deny() {
  local raw
  raw="$("$HOOKS/$1" <<<"$2" 2>&1)"
  code=$?
  out="$(jq -r '.hookSpecificOutput | "\(.permissionDecision) \(.permissionDecisionReason)"' <<<"$raw" 2>/dev/null || printf '%s' "$raw")"
}
# bootstrap-check.sh: a session starting in a checkout without the pinned tools is told to bootstrap.
mkdir -p "$WORK/fresh" "$WORK/ready/build/tools/bin"
git -C "$WORK/fresh" init -q
git -C "$WORK/ready" init -q
touch "$WORK/ready/build/tools/bin/swiftlint"
context bootstrap-check.sh "$(jq -n --arg cwd "$WORK/fresh" '{hook_event_name: "SessionStart", cwd: $cwd}')"
[ "$code" -eq 0 ] || fail "bootstrap-check should exit 0 (got $code): $out"
[[ "$out" == *scripts/bootstrap* ]] || fail "a checkout without build/tools/bin/swiftlint should be told to bootstrap: $out"
context bootstrap-check.sh "$(jq -n --arg cwd "$WORK/ready" '{hook_event_name: "SessionStart", cwd: $cwd}')"
[ -z "$out" ] || fail "a bootstrapped checkout should be silent: $out"
hook_wired SessionStart bootstrap-check.sh startup

# swift-bash-edits.sh: a Bash command that writes a .swift file is refused, so every Swift edit goes
# through Edit/Write and the format hook.
# decision <command> -> sets out (the permission decision and reason), code
decision() {
  deny swift-bash-edits.sh "$(jq -n --arg command "$1" --arg cwd "${2:-$ROOT}" '{hook_event_name: "PreToolUse",
    tool_name: "Bash", session_id: "w1", cwd: $cwd, tool_input: {command: $command}}')"
}
for command in "sed -i '' 's/a/b/' HealthTracker/Domain/Entities/Meal.swift" \
  "sed -Ei 's/a/b/' \"HealthTracker/My File.swift\"" "sed --in-place 's/a/b/' x.swift" \
  "perl -pi -e 's/a/b/' x.swift" "echo 'let a = 1' > HealthTracker/New.swift" "printf x >>x.swift" \
  "git show main:x.swift | tee x.swift" $'cat <<\'EOF\' > HealthTracker/New.swift\nstruct New {}\nEOF' \
  "cd HealthTracker && sed -i '' 's/a/b/' x.swift" "sed -i '' 's/a/b/' $ROOT/HealthTracker/Domain/Entities/Meal.swift" \
  $'gh pr create --body "notes" && git show HEAD:x.swift > HealthTracker/x.swift'; do
  decision "$command"
  [ "$code" -eq 0 ] || fail "swift-bash-edits should exit 0 (got $code): $out"
  [[ "$out" == deny* && "$out" == *Edit* ]] || fail "a Bash write to .swift should be denied, naming Edit: $command ($out)"
done
for command in "sed -n 1,20p x.swift" "sed 's/a/b/' x.swift > /dev/null" "cat x.swift" "grep -rn 'x > y.swift' ." \
  "swiftformat x.swift" "git mv a.swift b.swift" "sed -i '' 's/a/b/' notes.md" "xcodebuild build 2>&1 | tee build.log" \
  "echo 'write > a.swift later'" \
  $'gh pr create --title T --body "Summary\n\n- Move Old.swift -> New.swift and update callers"' \
  $'git commit -m "refactor\n\n- MealsView.swift -> MealsSectionView.swift (rename)"' \
  $'cat > /tmp/snippet.swift <<\'EOF\'\nlet x = 1\nEOF' "git show HEAD:X.swift > /tmp/old.swift" \
  'git show HEAD:X.swift > "$TMPDIR/old file.swift"'; do
  decision "$command"
  [ -z "$out" ] || fail "a command that writes no .swift file should pass: $command ($out)"
done
hook_wired PreToolUse swift-bash-edits.sh Bash

# gate-reminder.sh: a session stopping with Swift changed on the branch since the last green gate run
# (build/quality.json) is sent back to run the gate: a block whose reason Claude reads, once per
# session and gate run, and skipped when the stop already follows a Stop hook's block
# (stop_hook_active), so it can never loop.
# stop_message <repo> [PATH] [stop_hook_active] [session] -> sets out (the block's reason, or the raw
# output), code. Each call is a new session unless <session> is given.
stop_message() {
  local raw
  raw="$(jq -n --arg cwd "$1" --argjson active "${3:-false}" --arg session "${4:-g-$RANDOM$RANDOM}" '{hook_event_name: "Stop",
    session_id: $session, cwd: $cwd, stop_hook_active: $active}' | PATH="${2:-$PATH}" "$HOOKS/gate-reminder.sh" 2>&1)"
  code=$?
  out="$(jq -r 'select(.decision == "block") | .reason' <<<"$raw" 2>/dev/null || printf '%s' "$raw")"
  [ -z "$raw" ] || [ -n "$out" ] || fail "gate-reminder output should be a block with a reason: $raw"
}
GATE="$WORK/gate-repo"
git init -q -b main "$GATE"
gitc() { git -C "$GATE" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false "$@"; }
mkdir -p "$GATE/HealthTracker" "$GATE/build"
printf 'struct A {}\n' >"$GATE/HealthTracker/A.swift"
gitc add -A && gitc commit -q -m init
gitc switch -q -c feat/x
stop_message "$GATE"
[ "$code" -eq 0 ] && [ -z "$out" ] || fail "a branch without Swift changes should be silent (got $code): $out"
printf 'notes\n' >"$GATE/README.md"
stop_message "$GATE"
[ -z "$out" ] || fail "a non-Swift change should be silent: $out"
printf 'struct B {}\n' >"$GATE/HealthTracker/B.swift"
stop_message "$GATE"
[ "$code" -eq 0 ] || fail "gate-reminder should exit 0 (got $code): $out"
[[ "$out" == *scripts/quality* && "$out" == *table* ]] || fail "an untracked Swift file without a gate run should be reminded: $out"
stop_message "$GATE" "$PATH" false same
stop_message "$GATE" "$PATH" false same
[ -z "$out" ] || fail "a session already sent back for this gate run should be let through: $out"
touch -t 202601010000 "$GATE/HealthTracker/B.swift"
printf '{"passed": true}\n' >"$GATE/build/quality.json"
stop_message "$GATE"
[ -z "$out" ] || fail "a gate run newer than every Swift change should be silent: $out"
printf '{"passed": false}\n' >"$GATE/build/quality.json"
stop_message "$GATE" "$PATH" false same
[[ "$out" == *scripts/quality* ]] || fail "a red gate run should not count, and should re-arm the session's reminder: $out"
printf '{"passed": true}\n' >"$GATE/build/quality.json"
gitc add -A && gitc commit -q -m b
printf 'struct A { let a = 1 }\n' >"$GATE/HealthTracker/A.swift"
touch -t 202601010000 "$GATE/build/quality.json"
stop_message "$GATE" "$PATH" false same
[[ "$out" == *scripts/quality* ]] || fail "after a new gate run, a Swift edit newer than it should be reminded again: $out"
gitc add -A && gitc commit -q -m a
touch -t 202601010000 "$GATE/HealthTracker/A.swift" "$GATE/HealthTracker/B.swift"
stop_message "$GATE"
[ -z "$out" ] || fail "committed Swift older than the gate run should be silent: $out"
touch "$GATE/HealthTracker/B.swift"
stop_message "$GATE"
[[ "$out" == *scripts/quality* ]] || fail "a committed Swift change newer than the gate run should be reminded: $out"
rm "$GATE/HealthTracker/B.swift"
touch -t 202601010000 "$GATE/HealthTracker/A.swift"
stop_message "$GATE"
[ -z "$out" ] || fail "a deleted Swift file has no mtime to compare and should be silent: $out"
# A name find could read as an option, or that git would quote, is still compared.
for name in "-x.swift" "Ação.swift"; do
  printf 'struct C {}\n' >"$GATE/$name"
  stop_message "$GATE"
  [[ "$out" == *scripts/quality* ]] || fail "a new $name should be reminded: $out"
  rm -- "$GATE/$name"
done
gitc checkout -q -- HealthTracker/B.swift
touch "$GATE/HealthTracker/B.swift"
stop_message "$GATE" "$PATH" true
[ "$code" -eq 0 ] && [ -z "$out" ] || fail "a stop after a Stop hook's block should be let through (got $code): $out"
# A gate still running in the checkout (a live pid in build/quality.pids) will write its own table.
mkdir -p "$GATE/scripts" "$GATE/build/quality.pids"
printf '#!/bin/sh\nsleep 30\n' >"$GATE/scripts/quality"
chmod +x "$GATE/scripts/quality"
"$GATE/scripts/quality" &
gate_pid=$!
touch "$GATE/build/quality.pids/$gate_pid"
stop_message "$GATE"
[ -z "$out" ] || fail "a stop while a gate runs should be silent: $out"
kill "$gate_pid"
wait "$gate_pid" 2>/dev/null
stop_message "$GATE"
[[ "$out" == *scripts/quality* ]] || fail "a stale pid file should not silence the reminder: $out"
rm -rf "$GATE/scripts" "$GATE/build/quality.pids"
# A cloud session (no xcrun) runs the gate on CI instead, so it is never reminded.
mkdir -p "$WORK/no-xcrun-bin"
ln -sf "$(command -v jq)" "$WORK/no-xcrun-bin/jq"
for tool in git dirname find; do
  ln -sf "$(command -v "$tool")" "$WORK/no-xcrun-bin/$tool"
done
stop_message "$GATE" "$WORK/no-xcrun-bin:/bin"
[ -z "$out" ] || fail "a session without xcrun should be silent: $out"
stop_message "$WORK/no-repo"
[ "$code" -eq 0 ] && [ -z "$out" ] || fail "a cwd outside a checkout should be silent (got $code): $out"
# A worktree branched from origin/main while the local main lags behind it (T3 Code's worktrees):
# Swift that came from upstream is not this branch's change.
gitc switch -q main
gitc switch -q -c upstream
printf 'struct U {}\n' >"$GATE/HealthTracker/U.swift"
gitc add -A && gitc commit -q -m upstream
gitc update-ref refs/remotes/origin/main HEAD
gitc switch -q -c t3/fresh
rm -f "$GATE/build/quality.json"
stop_message "$GATE"
[ -z "$out" ] || fail "a clean branch off origin/main should be silent while main lags: $out"
printf 'struct T {}\n' >"$GATE/HealthTracker/T.swift"
stop_message "$GATE"
[[ "$out" == *scripts/quality* ]] || fail "a Swift change on a branch off origin/main should be reminded: $out"
rm "$GATE/HealthTracker/T.swift"
hook_wired Stop gate-reminder.sh Stop
# Subagents (Explore, review passes) are left alone: the orchestrator's own Stop covers the branch.
jq -e '.hooks | has("SubagentStop")' "$SETTINGS" >/dev/null && fail "gate-reminder should not run on SubagentStop"

[ "$failures" -eq 0 ]
