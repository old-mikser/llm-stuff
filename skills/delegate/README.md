# delegate

A user-invoked skill (`/delegate`): how the main session hands work to a helper and checks
what comes back. A helper is a headless omp (oh-my-pi) worker or a Claude subagent; the
[`agents-via-omp`](../../.claude/hooks/README.md) hook decides which. The model never loads
this skill on its own: type `/delegate` when you want it.

- `SKILL.md`: what goes to a helper, what a brief holds, how to send it, how to check the
  report, how to stop one.
- `plan.md`: implementing a written plan through omp. Claude plans and verifies, omp
  implements, and problems go back into the same omp session, two rounds at most.
- `plan-writers.md`: drafting a multi-item plan with one writer per item.
- `scripts/omp-run.py`: the runner. It wraps `omp -p --mode json`, takes the model from the
  helper's role (`--role`, read from `agents-via-omp.conf`), puts the repo's
  `.claude/helper-brief.md` in front of the brief, and prints `SESSION / STATUS / COST /
  BASE / COMMITS / DIRTY / LOG` plus the worker's final message. The git lines come from
  git, not from the worker.
- `omp/orchestrate-omp/`: the omp side of `--plan`. It adapts
  [`orchestrate`](../orchestrate/README.md) to omp's `task` tool and links to that skill's
  steps and worker brief, so there is one copy of each.

## A repo's own rules

Rules every helper in one repo must be told (commands never to run, files never to read)
go in `.claude/helper-brief.md` in that repo, committed with it. The runner and the hook
put it in front of every brief, so it is written for a reader who knows nothing else.
[`helper-brief.example.md`](helper-brief.example.md) is a starting point.

## Install

Needs:

- the [`agents-via-omp`](../../.claude/hooks/README.md) hook installed and registered, with
  its `agents-via-omp.conf`. Without the hook the skill still works; nothing holds a
  dispatch to it.
- for omp helpers, [omp](https://github.com/can1357/oh-my-pi) on `PATH` with a provider
  set up. The runner's default model is `opencode-go/deepseek-v4.1-flash`; set
  `DELEGATE_OMP_MODEL_JUDGEMENT` and `DELEGATE_OMP_MODEL_MECHANICAL` in the conf file, or
  `OMP_WORKER_MODEL`, for another.
- the whole repository cloned: `orchestrate-omp` reaches
  [`orchestrate`](../orchestrate/README.md) through relative links, so link, don't copy.

From the repository root:

```bash
ln -s "$PWD/skills/delegate" ~/.claude/skills/delegate
mkdir -p ~/.omp/agent/skills
ln -s "$PWD/skills/delegate/omp/orchestrate-omp" ~/.omp/agent/skills/orchestrate-omp
```

Check it: `tests/omp-run.test.sh` drives the runner against a stand-in `omp`, and this
sends one real brief for well under a cent:

```bash
echo "Report the first line of README.md and nothing else." > /tmp/brief.md
python3 ~/.claude/skills/delegate/scripts/omp-run.py --cwd "$PWD" --read-only --brief /tmp/brief.md
```
