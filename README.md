# llm-stuff

Personal Claude Code configuration I reuse across machines: hooks, skills and
a mod. Each has its own README with install steps.

| Kind | Where | What |
|------|-------|------|
| Hooks | [`.claude/hooks/`](.claude/hooks/README.md) | Seven shell hooks: completion and attention chimes, comment-policy enforcement and its commit-time layer, a `--no-verify` guard, and a config switch that decides whether a helper is a Claude subagent or a headless omp worker. |
| Skill | [`skills/orchestrate/`](skills/orchestrate/README.md) | `/orchestrate <plan paths>`: runs a plan's tasks through subagents, verifies once, reviews, closes the plan. |
| Skill | [`skills/grill/`](skills/grill/README.md) | Interviews you in numbered rounds about a plan; Matt Pocock's `grilling`, slightly updated. |
| Skill | [`skills/grill-docs/`](skills/grill-docs/README.md) | "Grill with docs" or `/grill-docs`: `grill` plus `domain-modeling`, Matt Pocock's `grill-with-docs`, slightly updated. |
| Skill | [`skills/verify-review/`](skills/verify-review/README.md) | `/verify-review` with a pasted review: re-derives each claim at the review's own pin, grades fact and fix apart, reports in plain English. |
| Skill | [`skills/review-plan/`](skills/review-plan/README.md) | `/review-plan <plan>`: re-checks its facts at their pins, tests the design at its seams and the deployed config, lists touch-list misses, then rewrites the plan on your rulings. |
| Skill | [`skills/delegate/`](skills/delegate/README.md) | `/delegate`: how the main session hands a dig, a task or a plan to a helper and checks the result; with omp helpers, Claude plans and verifies and omp implements. |
| Mod | [`mods/ctx-footer/`](mods/ctx-footer/README.md) | Model, effort and context size in the prompt footer, tinted when the prompt cache is cold. |
