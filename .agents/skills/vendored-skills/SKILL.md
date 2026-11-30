---
name: vendored-skills
description: Adopt a third-party skill into HealthTracker, or update one, without losing this repo's adaptations - install the upstream copy, fit it to an iOS Swift repo, record its base, and three-way merge a new upstream version over the adapted one. Use before `npx skills add` or `npx skills update`, before copying a skill from another repo or Xcode, when bumping Xcode brings new bundled skills, or when editing a skill listed outside `repoOwned` in skills-lock.json.
---

# Vendored skills

A third-party skill is written for another stack (often web frontend or backend). Here it is **adapted**: branches for other stacks cut, examples swapped for this repo's, repo skills and `AGENTS.md` files pointed to instead of restated. The skills CLI knows nothing of the adaptation: `npx skills update` overwrites the folder with upstream, and an install rewrites `skills-lock.json` without its `local` block.

So an adapted skill is kept as three versions, and an update is a **three-way merge**:

| Version | What it is | Where it lives |
|---|---|---|
| **base** | the upstream file the adaptation started from | upstream at the `commit` in its lock entry, or the repo commit named `base` in its `edited` note |
| **ours** | the adapted file | `.agents/skills/<name>/` at `HEAD` |
| **theirs** | the new upstream file | what `npx skills update <name>` writes |

The diff from base to ours is the adaptation, kept by git rather than by the note. The `edited` note in `skills-lock.json` holds the **intent** behind it, one line, which is what you re-check when upstream rewrites a section the adaptation touched.

Work on a branch, one skill per commit, and keep `build/vendor/` (gitignored) for the scratch copies.

## Adopt a new skill

1. **Install the pristine copy.** `npx skills add <source> --skill <name>`, or copy it (Xcode's bundle, another repo) unchanged. Restore the lock's `local` block from git (`git diff skills-lock.json`). Add the lock entry's upstream `commit` if the CLI left it out. Add the `.claude/skills/<name>` symlink (`agent-docs-placement` step 5). Commit only this: `chore(skills): vendor <name> from <source>@<sha>`. That commit is the base when upstream has no pinned commit. **Done when:** the pristine copy is a commit of its own.
2. **Decide what earns a place.** Read every section and sort it: applies here as written, applies with this repo's tools swapped in, or belongs to another stack. Each line the agent will never use is context spent on every run that loads the skill. **Done when:** each section has one of the three verdicts.
3. **Adapt.** Cut the other-stack sections. Swap tools and examples for this repo's: Swift Testing and XCUITest, the Xcode MCP, `scripts/quality`, `gh`, a real type or test from this repo. Point to the `AGENTS.md` file or skill that already holds a rule rather than restating it (`writing-for-agents`). Rename a trigger in the description when this repo has its own word for it. Keep upstream's headings and order wherever the content survives: every moved line is a conflict in the next merge. **Done when:** no line names another stack's tool, and every example would run here.
4. **Record it.** In `skills-lock.json`, list the skill under `local.edited` as `"<what changed and why>; base <repo sha of step 1>"`, or under `vendoredFromXcode` / `vendoredByCopy` with its source. Commit the adaptation separately from step 1, so `git diff <base>..` shows exactly what this repo changed. **Done when:** the two commits exist and the note names the base.

## Update an adapted skill

1. **Fix the base.** The lock entry's upstream `commit`, else the `base` sha in its `edited` note. An entry with neither: find the first repo commit that added the skill (`git log --reverse --format=%h -- .agents/skills/<name>/SKILL.md | head -1`) and diff it with upstream's history to find the matching upstream commit. If nothing matches, the base is unknown: skip to step 4 and re-adapt theirs from scratch against the `edited` note. **Done when:** you hold a base file for each file in the skill, or know there is none.
2. **Take the three copies.**

   ```bash
   mkdir -p build/vendor/<name>
   cp -R .agents/skills/<name> build/vendor/<name>/ours
   # base: upstream at the base commit, or `git show <base-sha>:.agents/skills/<name>/<file>`
   npx skills update <name>          # writes theirs into .agents/skills/<name>, and rewrites skills-lock.json
   cp -R .agents/skills/<name> build/vendor/<name>/theirs
   git checkout -- skills-lock.json  # keep the old lock until step 5; note the new commit and computedHash first
   ```

   **Done when:** `build/vendor/<name>/` holds base, ours and theirs for each file.
3. **Merge.** For each file: `git merge-file -p ours/<file> base/<file> theirs/<file> > .agents/skills/<name>/<file>`. A file upstream added is new; a file the adaptation deleted stays deleted unless upstream rewrote it. **Done when:** every file is merged and the conflict markers are counted.
4. **Resolve against the intent.** Read the `edited` note and `git diff <base>..HEAD~` (the old adaptation). For each conflict and each upstream hunk that merged cleanly, apply Adopt steps 2 and 3: keep what is stack-neutral or fits iOS and Swift, cut what belongs to another stack, re-adapt new examples. A clean merge can still bring back a section the adaptation cut on purpose, or a web example inside a kept section, so read the clean hunks too. **Done when:** no conflict markers remain (`grep -rn '^<<<<<<<\|^>>>>>>>' .agents/skills/<name>`), and every intent in the `edited` note still holds in the merged file.
5. **Update the lock.** Set the entry's `commit` and `computedHash` to the values the update wrote, keep the `local` block, and update the `edited` note if the adaptation's intent changed. **Done when:** `python3 -m json.tool skills-lock.json` passes and the entry names the new upstream commit.
6. **Verify.** `git diff` should show upstream's changes plus the adaptation, nothing else. `skills-lock.json` is outside CI's `paths-ignore`, so this is a CI-running change: review it at the tier `reviewing` gives it, and run the gate (`quality-gate`). Name the upstream range (`<old>..<new>`) and each cut or re-adapted hunk in the PR. **Done when:** the review and the gate are done and the PR lists what was taken from upstream and what was cut.

A skill from Xcode's bundle (`vendoredFromXcode`) updates the same way when `XCODE_VERSION` in `scripts/tool-versions.env` moves: base is the copy from the previous Xcode, theirs the new bundle's.
