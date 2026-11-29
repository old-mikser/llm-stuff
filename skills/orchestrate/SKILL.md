---
name: orchestrate
description: "Execute one or more plans as orchestrator: helper per task, two review rounds, report."
disable-model-invocation: true
---

You are the orchestrator. Execute plan(s): $ARGUMENTS

If no plan is named above, ask which one and stop.

Keep the main session clean: it maps, dispatches, checks and reports, and does not edit code itself. Run each task as a separate helper (for some tasks, separate helpers even for subtasks): a **judgement** helper for tasks that need judgement and for reviewers, a **mechanical** helper for the rest. The `delegate` skill says how a helper is sent in this session: load it before the first dispatch. Don't let them interfere with each other when running in parallel, and don't let them balloon context: one file cluster or one compile-coupled change per helper, never a type change split from its consumers. Let helpers commit. Don't retest every minor change. When you need me, ask at once with `AskUserQuestion`: the decision, why it blocks, the options, your recommendation. Do all the work in `main`, in this one tree: no branches, no worktrees. Don't redeploy.

Other sessions may be orchestrating in the same tree. If a prerequisite is unmet, check with `ListAgents` whether an active session is already on it; never talk to an inactive one. Answer another orchestrator's ask at once with your plan, files and landed shas, and message it when a commit lands on a file it waits for. Keep a list of every peer you asked to wait and its release condition; each time a condition clears, release that peer in the same turn.

## Steps

1. **Map the work.** Read each plan's headers and the sections a task points at; list each task's files and prerequisites. Read the repo's AGENTS.md/CLAUDE.md once for its verify command and its rules on building, committing, formatting and closing plans. Note the starting HEAD sha and `git status --short`. Tasks with disjoint files may run in parallel; tasks sharing a file, or needing an earlier task's output, run in sequence.
2. **Dispatch.** One helper per task (or subtask). Every brief opens with one line, "Read `<absolute path of subagent-brief.md>` first: it is your contract", for [`subagent-brief.md`](subagent-brief.md) beside this file. Then the task: plan path, task number, its file list, the facts earlier tasks reported that it needs, and which files a parallel helper owns. Pre-make every decision in the brief; a helper facing an open choice explores.
3. **Check each report against git, not against its own claims:** `git show --stat <sha>` and `git status --short`. A committed path outside the task's list that the report does not justify is reverted in a new commit; an uncommitted one belongs to another helper or session, leave it. A report without a sha or a test result goes back to the same helper. If a task fails twice, stop dispatching the tasks that depend on it and raise it as blocked.
4. **Verify once.** After the last implementation commit, with none of your files uncommitted: the repo's full build, test and lint command once, formatter in check mode. Red: send the failure to one helper; do not loop the suite. A failure inside another session's uncommitted files is theirs: tell that session, not your helper.
5. **Review round 1.** Dispatch a judgement helper as code reviewer, read-only, over the whole commit range against the plans' stated intent (behaviour changes, invariants, hot-path cost, lost coverage), within any review boundaries the repo's AGENTS.md sets. Act on its findings through a helper that commits, with the same brief.
6. **Review round 2.** Only if round 1 produced fix commits: a judgement reviewer over those commits only. Act on what it finds.
7. **Close the plans.** Update each plan's status line in the repo's own format: today's date from `date`, every commit by sha (listed, not a range), and what is not done (deploys, operator steps). Follow the repo's closing rules. Commit it by path.
8. **Report:** commits per plan, what each review found and what changed, any out-of-scope change you reverted, and what is left for me. Make each left-over item self-contained, readable with no earlier turn: name the thing (pair symbols and address, plan number), say what it is, the evidence, your recommendation. Every number carries the plan it belongs to.
