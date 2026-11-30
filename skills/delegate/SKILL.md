---
name: delegate
description: "Helpers: hand a dig, a task or a written plan to a helper (a headless omp worker or a Claude subagent) and check what comes back. Load before the first helper of a session, or when the user says delegate / hand off / let omp implement."
---

# Helpers

A **helper** is a separate worker with its own context: a headless omp worker or a
Claude subagent, whichever the session-start note names. The `agents-via-omp` hook
holds every dispatch to that choice, so this file names two **roles** and never a model:

- **judgement**: plan writers and reviewers;
- **mechanical**: edits by a clear spec, lookups, digs.

## What goes to a helper

- **A dig** over about 5 reads of logs, a database or a chain: a read-only helper, given
  the known facts and a cap on the report. Keep only its conclusions.
- **Large multi-file work** after the plan is approved. A quick edit stays inline.
- **A written plan**: with omp helpers follow [`plan.md`](plan.md); with Claude subagents
  the user runs `/orchestrate`.
- **Drafting a multi-item plan**: [`plan-writers.md`](plan-writers.md).

## The brief

The brief is all the helper knows. Write it to a file.

- **One unit**: one file cluster or one compile-coupled change, a type change together
  with its consumers. Helpers overrun any budget you state, so the unit's size is the
  only cap that holds.
- **Every decision made**: names, signatures, libraries, the file list. A helper facing
  an open choice explores.
- **What is known and what is ruled out**, so it does not re-derive either.
- **The report you want** and its length.
- "If a failure looks like a production bug, stop and report."

Repo rules stay out of the brief: the repo's `.claude/helper-brief.md` is put in front of
every brief automatically (the runner does it for omp, the hook for a subagent). A rule
every helper in a repo needs is added to that file.

## Send it

**omp worker**, through Bash with `run_in_background: true`; wait for the notification:

```bash
python3 ~/.claude/skills/delegate/scripts/omp-run.py --cwd <repo> \
  --role <judgement|mechanical> [--read-only] --brief <file>
```

Limits default to $1 and 20 minutes: `--max-cost 2`, `--max-time 40m` (a time needs its
unit). Exit 3 means the cost limit was hit: treat the work as partial and ask the user
before raising it. Exit 4 means the time limit was hit: the work is partial, so resume
with a longer `--max-time`. A follow-up goes to the same session:
`--resume <SESSION> --brief <file>`.

**Claude subagent**, through the Agent tool with the role's `model` from the session-start
note, as a fresh helper with its own brief. Add to the brief of one that builds or tests:

- "Run verification as plain Bash with a long `timeout` (600000 ms), in the foreground."
- "Wait on the log file, never on `pgrep -f`": the pattern matches the waiting shell.

A follow-up goes to the same helper with SendMessage.

## Check the report

A helper's report is a claim. Helpers commit when told not to, edit outside their file
list and misreport what they changed.

1. Compare `git status --short` and `git diff --stat <base>..HEAD` with the brief. The
   runner prints these as `BASE`, `COMMITS` and `DIRTY` (what is newly dirty since the run began).
2. Revert an out-of-scope change in a new commit.
3. Re-derive a number before quoting it.

Done when every changed path is one the brief named or one you reverted.

## Stop a helper

"Stop" means a message: "finish the current piece, commit it green, stop, report what is
left". The rest goes to fresh helpers. A message reaches a subagent at its next tool step,
so say it is queued. An omp run takes no message mid-run; it ends at its limits. Killing a
helper of either kind needs the user's yes first.
