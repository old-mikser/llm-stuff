# orchestrate

A user-invoked skill (`/orchestrate <plan paths>`). The main session stays an orchestrator: it
maps a plan's tasks, dispatches one helper per task with the shared
[`subagent-brief.md`](subagent-brief.md), runs the
full suite once, and puts the result through up to two review rounds before it closes
the plan.

Install by linking it into your skills directory, from the repository root:

```bash
ln -s "$PWD/skills/orchestrate" ~/.claude/skills/orchestrate
```

How a helper is sent comes from the [`delegate`](../delegate/README.md) skill. Its omp side,
`orchestrate-omp`, links to this skill's steps and brief, so a change here changes both.
