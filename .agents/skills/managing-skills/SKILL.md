---
name: managing-skills
description: Add, edit, update or remove a HealthTracker agent skill - repo-owned, installed with the skills CLI, exported from Xcode or copied from another repo - and keep `.agents/skill-sources.json` true. Use before any change under `.agents/skills/` or `.claude/skills/`, before `npx skills add|update|remove` or `xcrun agent skills export`, before copying a skill in, when Xcode is bumped, or when editing `skills-lock.json`.
---

# Managing skills

Every skill has a row in `.agents/skill-sources.json`: its **origin**, where it came from, the pinned **upstream** version, the **base** commit holding the unedited upstream copy, and one line on this repo's **edits**. That file's `comment` defines each field. The skills CLI never reads or writes it, so it survives `npx skills install` and `update`. `skills-lock.json` belongs to the CLI: change it only through the CLI.

A third-party skill is written for another stack (often web frontend or backend). Here it is **adapted**: other-stack branches cut, examples swapped for this repo's, existing docs pointed to instead of restated. Upstream tools know nothing of the adaptation and overwrite it, so an adapted skill is kept as three versions and updated by a **three-way merge**:

- **base**: the upstream copy the adaptation started from. It is the repo commit in `base`, else upstream at the pinned version.
- **ours**: the adapted copy at `HEAD`.
- **theirs**: the new upstream copy.

The diff from base to ours is the adaptation, and git keeps it. The `edits` line holds the intent, which you check a merge against.

| Origin | Pinned version in | Fetch theirs with |
|---|---|---|
| `repo` | nothing: this repo is upstream | n/a |
| `skills-cli` | `commit` in `skills-lock.json` | `npx skills update <name>` (writes over `.agents/skills/<name>`) |
| `xcode` | `upstream`: the Xcode version (`xcodebuild -version`) | `xcrun agent skills export` on the Mac (`--help` for the output flag), into `build/vendor/<name>/theirs` |
| `copy` | `upstream`: `<repo>@<sha>` | the file at the new sha of `source` in that repo |

Work on a branch, one skill per commit. Keep scratch copies in `build/vendor/<name>/` (gitignored).

## Wiring

A skill's folder is `.agents/skills/<name>/` with its `SKILL.md`, plus the symlink `.claude/skills/<name> -> ../../.agents/skills/<name>` and optionally `agents/openai.yaml` (`tdd` has one), and its row in `.agents/skill-sources.json`. Add, update and remove each end with all four in step.

## Add

- **Repo-owned:** `agent-docs-placement` decides that the material earns a skill and not a line elsewhere; `writing-for-agents` covers the wording. Wire it with `origin: "repo"`.
- **Third-party**, any origin:
  1. **Install the unchanged copy** (`npx skills add <source> --skill <name>`, the Xcode export, or a copy), wire it with `edits: null`, and commit only that: `chore(skills): add <name> from <source>`. Record that commit's sha as `base` in a follow-up edit, and set `upstream` (for `skills-cli`, check the CLI wrote `commit` to the lock). **Done when:** the unchanged copy is a commit of its own and its row names its origin, source and upstream.
  2. **Sort every section:** applies as written, applies with this repo's tools swapped in, or belongs to another stack. A line the agent never uses is context spent on every run that loads the skill. **Done when:** every section has one of the three verdicts.
  3. **Adapt** in a second commit. Cut the other-stack sections. Swap tools and examples for this repo's: Swift Testing and XCUITest, the Xcode MCP, `scripts/quality`, `gh`, a real type or test from this repo. Point to the `AGENTS.md` file or skill that already holds a rule rather than restating it. Keep upstream's headings and order wherever the content survives, because every moved line is a conflict in the next merge. Write the intent in `edits`. **Done when:** no line names another stack's tool, every example would run here, and `edits` says what changed and why.

## Edit

- **`repo`:** edit it.
- **Third-party:** if `edits` is null and `base` is null, the skill is still unedited at `HEAD`: set `base` to `git log -1 --format=%h -- .agents/skills/<name>` first. Then edit it the way Add step 3 does, and add the change's intent to `edits`. **Done when:** the row's `edits` covers this change.

## Update a third-party skill

1. **Fix the base.** Take `base`, else upstream at the pinned version. With neither, find the repo commit that first added the skill (`git log --reverse --format=%h -- .agents/skills/<name> | head -1`) and check its message says it added the copy unchanged. If no base can be found, skip to step 4 and adapt theirs from scratch against `edits`. **Done when:** you hold a base copy of each file in the skill, or know there is none.
2. **Take the three copies** into `build/vendor/<name>/`, working from the repo root: `cp -R .agents/skills/<name> build/vendor/<name>/ours`; each base file into `build/vendor/<name>/base/<file>`, from `git show <base>:.agents/skills/<name>/<file>` or upstream; theirs per the origin table, into `build/vendor/<name>/theirs`. `npx skills update` writes theirs over the skill folder and rewrites `skills-lock.json`: copy the folder to `theirs`, then restore ours with `git checkout -- .agents/skills/<name>` and keep the new lock. **Done when:** base, ours and theirs exist for each file.
3. **Merge** each file, from the repo root: `v=build/vendor/<name>; git merge-file -p $v/ours/<file> $v/base/<file> $v/theirs/<file> > .agents/skills/<name>/<file>`. A file new upstream comes in; a file the adaptation deleted stays deleted unless upstream rewrote it. **Done when:** every file is merged and the conflicts are counted.
4. **Resolve against the intent.** Read `edits` and the old adaptation (`git diff <base> HEAD -- .agents/skills/<name>`). For each conflict and each hunk that merged cleanly, apply Add steps 2 and 3. A clean merge can bring back a section the adaptation cut on purpose, or a web example inside a kept section, so read the clean hunks too. **Done when:** `grep -rn '^<<<<<<<\|^>>>>>>>' .agents/skills/<name>` finds nothing, and every intent in `edits` still holds.
5. **Record it.** Set `upstream` to the new version (`skills-cli`: the lock's new `commit`), set `base` to the commit that brings in theirs if you committed it unchanged first, and update `edits` if the intent changed. **Done when:** the row names the new version.

## Remove

`npx skills remove <name>` for a `skills-cli` skill (it updates the lock), else delete the folder. Remove the symlink and the row. Then search for the name (`agent-docs-placement` step 6): `AGENTS.md` routing tables, other skills, `.claude/hooks/`, `.claude/settings.json`. **Done when:** the search finds only history.

## Verify

`python3 -m json.tool .agents/skill-sources.json` passes, and every folder in `.agents/skills/` and `.claude/skills/` has a row. `git diff` shows only what this change meant to bring: for an update, upstream's changes plus the kept adaptation. Review at the tier `reviewing` gives the diff. Changes under `.agents/` and `.claude/skills/` are docs-tier for CI, but `skills-lock.json` is not: a CLI change runs `lint` and `test`. For an update, name the upstream range and each hunk you cut or re-adapted in the PR.
