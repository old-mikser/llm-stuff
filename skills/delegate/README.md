# delegate

A model-invoked skill, also `/delegate`: how the main session hands work to a helper and
checks what comes back. A helper is a headless omp (oh-my-pi) worker or a Claude subagent;
the [`agents-via-omp`](../../.claude/hooks/README.md) hook decides which, and points every
session at this skill.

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

A repo's own rules for helpers (commands never to run, files never to read) go in
`.claude/helper-brief.md` in that repo.

Install by linking, from the repository root. Link rather than copy: `orchestrate-omp`
reaches `orchestrate` through relative links.

```bash
ln -s "$PWD/skills/delegate" ~/.claude/skills/delegate
mkdir -p ~/.omp/agent/skills
ln -s "$PWD/skills/delegate/omp/orchestrate-omp" ~/.omp/agent/skills/orchestrate-omp
```

Tests: `tests/omp-run.test.sh` drives the runner against a stand-in `omp`.
