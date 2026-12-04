#!/usr/bin/env bash
# Tests .claude/skills/cleanup-worktrees/cleanup.sh (dry run) in a throwaway repo, with `gh` and `xcrun` stubbed.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CLEANUP="$ROOT/.claude/skills/cleanup-worktrees/cleanup.sh"

# A git hook's GIT_DIR would point the commands below at the real repo.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
failures=0

fail() {
  printf '  FAIL: %s\n' "$1"
  failures=$((failures + 1))
}

# Stub gh: `gh api repos/.../commits/<sha>/pulls --jq <filter>` answers from $PULLS/<sha>.json, and
# like the real one prints an error body and exits 1 for a commit GitHub does not have.
mkdir -p "$TMP/bin" "$TMP/pulls"
cat >"$TMP/bin/gh" <<'EOF'
#!/bin/sh
sha="${2%/pulls}"
file="$PULLS/${sha##*/}.json"
[ -f "$file" ] || { echo '{"message":"No commit found"}'; exit 1; }
jq -r "$4" "$file"
EOF
cat >"$TMP/bin/xcrun" <<'EOF'
#!/bin/sh
echo '{"devices":{}}'
EOF
chmod +x "$TMP/bin/gh" "$TMP/bin/xcrun"

git init -q --bare "$TMP/origin.git"
git init -q -b main "$TMP/repo"
cd "$TMP/repo" || exit 1
git config user.name t
git config user.email t@example.com
git commit -q --allow-empty -m init
git remote add origin "$TMP/origin.git"
git push -q origin main

# Each worktree has a commit on no remote branch, as after a squash merge, a deleted branch and a prune.
for name in merged closed unpushed; do
  git worktree add -q -b "$name" "$TMP/wt-$name"
  git -C "$TMP/wt-$name" commit -q --allow-empty -m "$name"
done
echo '[{"merged_at":"2026-11-20T18:14:19Z"}]' >"$TMP/pulls/$(git rev-parse merged).json"
echo '[{"merged_at":null}]' >"$TMP/pulls/$(git rev-parse closed).json"

out="$(HOME="$TMP" PULLS="$TMP/pulls" PATH="$TMP/bin:$PATH" "$CLEANUP" 2>&1)" ||
  fail "dry run should exit 0, got: $out"
grep -q "^  remove .*/wt-merged$" <<<"$out" || fail "should remove a worktree whose PR was squash-merged, got: $out"
grep -q "^  KEEP  .*/wt-closed " <<<"$out" || fail "should keep a worktree whose PR was not merged, got: $out"
grep -q "^  KEEP  .*/wt-unpushed " <<<"$out" || fail "should keep a worktree GitHub has no commit for, got: $out"

[ "$failures" -eq 0 ]
