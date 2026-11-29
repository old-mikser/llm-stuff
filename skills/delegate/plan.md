# Implement a plan through omp

You plan and verify; omp implements. Fixes go back to omp, not into your own edits.

## 1. Plan

Write the plan with the user if there is none, in the repo's plan directory
(`.plans/<slug>.md` when the repo has none). A weaker model executes it, so each numbered
task carries its exact file list, the concrete change, every decision already made, its
test, and the tasks it depends on. The plan names the verify command (build, tests,
lint). Show it to the user and get a go-ahead, unless they said to run straight through.

## 2. Hand off

Commit the plan file. If other uncommitted changes remain, ask the user whether to
commit, stash or proceed. Then, through Bash with `run_in_background: true`:

```bash
python3 ~/.claude/skills/delegate/scripts/omp-run.py --cwd <repo> \
  --plan <plan path> --verify "<cmd>" [--direct] [<overrides>]
```

- Default: omp's `orchestrate-omp` skill runs one worker per task, the suite once, and up
  to two review rounds, within $3 and 60 minutes.
- `--direct`: one worker and no orchestrator, for a single task of about 3 files, within
  $1 and 20 minutes.
- Overrides are plain words the orchestrator obeys: `skip review`, `one review round`,
  `no commits`.

Tell the user it is running. Wait for the notification.

## 3. Verify

The report's `BASE`, `COMMITS` and `DIRTY` lines are git's; the rest is the worker's claim.

1. Read `git diff <BASE>..HEAD` against the plan, task by task: each task done, nothing
   outside its file list, no stubs, skipped tests, weakened assertions or swallowed errors.
2. Run the verify command yourself.
3. Answer anything under `BLOCKED`, through the user when the decision is theirs.

## 4. Fix loop

Write the problems to a file as a numbered list (file:line, expected against actual, the
failing test output) and send it to the same session:

```bash
python3 ~/.claude/skills/delegate/scripts/omp-run.py --cwd <repo> \
  --resume <SESSION> --brief <fix list>
```

Two rounds at most. Still wrong after that: stop and tell the user what is left, with
your recommendation (fix by hand, re-plan, or a stronger model with `--model`).

## 5. Report

Commits (`<BASE>..HEAD`), the verify result, what you checked, the fixes omp made, the
total of the `COST` lines, and what is left. Close the plan in the repo's format. Pushing
is the user's call.
