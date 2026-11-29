---
name: orchestrate-omp
description: "Execute one or more written plan files as an orchestrator inside omp: map the tasks, dispatch `task` subagents per task (parallel when files are disjoint), verify the full suite once, run up to two read-only `reviewer` rounds, then report. Use ONLY when explicitly asked to orchestrate plan execution (e.g. by the Claude Code `delegate` skill); never auto-trigger for ordinary coding requests."
metadata:
  source: "https://github.com/old-mikser/llm-stuff/tree/main/skills/orchestrate"
  adapted-for: "omp (oh-my-pi) task tool; usually driven headless by Claude Code"
---

# Orchestrate (omp)

You are the orchestrator. Execute the plan(s) named in the prompt by following the
**Steps** section of [`orchestrate.md`](orchestrate.md), steps 1 to 8 in order. That
file was written for an interactive session; everything above its Steps heading is
replaced by this file, and where a step and this file differ, this file wins.

Keep the main session clean: map, dispatch, check, report. Every implementation and
every review runs in a subagent; you edit no code and review none of your own work.

## Headless

You run headless (`omp -p`), driven by a Claude Code session that wrote the plan and
verifies your work afterwards. Nobody answers a question mid-run.

- A decision that blocks a task: finish every task that does not depend on it, then put
  it under `BLOCKED` in the final report. The caller resumes this session with the answer.
- No plan path in the prompt: reply `BLOCKED: no plan path given` and stop.
- The prompt may say `skip review`, `one review round`, `no commits`, or name a verify
  command. Obey it.
- No deploys, no push, no ssh, no writes to remote services. Builds and tests run in the
  foreground.

## A helper is a `task` item

- Workers are `agent: "task"` (edit and bash). Reviewers are `agent: "reviewer"`
  (read-only). Give each item a CamelCase `name` (`T1ParserTypes`) for the report.
- `context` holds the shared contract: the full contents of
  [`subagent-brief.md`](subagent-brief.md), then the repo's `.claude/helper-brief.md` when
  that file exists, then the plan path. This replaces the "read it first" line of step 2.
- Each item's `task` holds the task-specific instructions; `solutionSpace` holds its file
  list and constraints.
- Several items in one `task` call run in parallel: batch only tasks with disjoint files.
- A helper cannot be resumed. "Goes back to the same helper" in step 3 means a new item
  whose `task` carries the previous report, the sha(s), and exactly what is missing.
- Other sessions show up only in git: `git status --short` and `git log --oneline -5`.
  Uncommitted files you did not create stay untouched.

## Steps that differ

- **Step 7, closing plans:** only when the repo's rules say how. Otherwise leave the plan
  file untouched; the caller closes it.
- **Step 8, the report:** the caller parses it, so use exactly these sections:

  ```
  ## RESULT: done | partial | blocked
  ## COMMITS
  <sha> <subject>   (task N)
  ## VERIFY
  <exact command> -> <pass counts or failure tail>
  ## REVIEW
  round 1: <findings, and which were fixed in which sha / which were rejected and why>
  round 2: ...
  ## DEVIATIONS
  <task N: what differs from the plan and why>
  ## BLOCKED
  <decision, why it blocks, options, recommendation>  (or "none")
  ## NOTES
  <anything the caller must know: pre-existing failures, files you left alone>
  ```
