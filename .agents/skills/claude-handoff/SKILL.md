---
name: claude-handoff
description: Hand the current conversation off to a fresh background agent that picks up the work immediately.
argument-hint: "What will the next session be used for?"
disable-model-invocation: true
---

Write a handoff summary of the current conversation so a fresh agent can continue the work. Save it to the temporary directory of the user's OS, then launch a background agent seeded with it as its prompt: `claude --bg --name "<descriptive name>" -- "$(cat <summary file>)"`. Passing the file keeps the shell from running backticks or expanding `$` in the summary. It starts in the current working directory and returns immediately; the user manages it with `claude agents`.

Work that edits files starts in a new worktree from `origin/main`, unless it continues an existing branch. Create it, then run the launch command above as `(cd <worktree> && claude --bg …)`; the subshell keeps this session in its own directory:

```bash
git fetch origin main
git worktree add --no-track -b <type>/<name> <main checkout>/.claude/worktrees/<type>-<name> origin/main
```

Always pass `-n`/`--name` with a descriptive name (e.g. `--name "Fix login bug"`); it sets the display name shown in the job list, session picker, and terminal title.

Include a "suggested skills" section in the summary, naming which skills the next agent should call the Skill tool for.

Do not duplicate content already captured in other artifacts (specs, plans, ADRs, issues, commits, diffs). Reference them by path or URL instead.

Redact any sensitive information, such as API keys, passwords, or personally identifiable information, since the summary becomes the agent's prompt.

In T3 Code, `claude --bg` runs outside T3 Code's thread list: tell the user so, and that forking this thread carries its context over in T3 Code.

If the user passed arguments, treat them as a description of what the next session will focus on and tailor the summary accordingly.
