#!/usr/bin/env bash
# Claude Code hook on Bash, for PreToolUse, PostToolUse and PostToolUseFailure: gives a .swift file
# that a Bash command writes in the checkout it runs in (one of this project's), however it writes
# it (a python script, bash -c, a codemod), the same check as an Edit. PreToolUse marks the time, per tool call;
# after the command, each .swift file changed since then (by status change time, so a file moved in
# counts) that differs from HEAD or is new goes through that checkout's format-swift.sh, whose
# findings reach the agent on stderr with exit 2. A file a checkout, merge or pull brought in equals
# HEAD and is skipped. More than MAX_FILES files get one note to run scripts/quality instead.
# Known gaps: with no mark (no PreToolUse run) it checks nothing; a backgrounded command's later
# writes go unchecked; a write into another checkout (a worktree, from the main one) goes unchecked;
# another writer in the same checkout during the call is checked too.
set -uo pipefail
# shellcheck source=lib.sh
source "$(dirname "$0")/lib.sh"
MAX_FILES=30

mark="$(state_path "bash-swift-writes-$(field .tool_use_id)")"
if [ "$(field .hook_event_name)" = PreToolUse ]; then
  mkdir -p "$(dirname "$mark")" && touch "$mark"
  exit 0
fi
[ -e "$mark" ] || exit 0
checkout="$(own_checkout "$(field .cwd)")" || {
  rm -f "$mark"
  exit 0
}

touched="$(find "$checkout" \( -path "$checkout/build" -o -path "$checkout/.git" -o -path "$checkout/.claude/worktrees" \) \
  -prune -o -type f -name '*.swift' -cnewer "$mark" -print)"
rm -f "$mark"
[ -n "$touched" ] || exit 0
differs="$(git -C "$checkout" -c core.quotepath=off diff --name-only HEAD -- '*.swift'
  git -C "$checkout" -c core.quotepath=off ls-files --others --exclude-standard -- '*.swift')"
changed=""
while IFS= read -r file; do
  grep -qxF -- "${file#"$checkout"/}" <<<"$differs" && changed+="$file"$'\n'
done <<<"$touched"
[ -n "$changed" ] || exit 0

count="$(grep -c . <<<"$changed")"
if [ "$count" -gt "$MAX_FILES" ]; then
  echo "swift-bash-writes hook: this command changed $count .swift files, too many to check one by one; run scripts/quality --fast." >&2
  exit 2
fi

# The checkout's own hook, so lint uses that checkout's .swiftlint.yml and baseline.
format_hook="$checkout/.claude/hooks/format-swift.sh"
[ -x "$format_hook" ] || format_hook="$(dirname "$0")/format-swift.sh"
status=0
while IFS= read -r file; do
  [ -n "$file" ] || continue
  jq -n --arg path "$file" '{hook_event_name: "PostToolUse", tool_input: {file_path: $path}}' |
    "$format_hook" || status=2
done <<<"$changed"
exit "$status"
