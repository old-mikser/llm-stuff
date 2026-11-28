#!/usr/bin/env python3
# PreToolUse hook (Agent): in a session started with DELEGATE_AGENTS=omp, denies
# subagent dispatch and points Claude at the headless omp runner instead.
import json, os, sys

DEFAULT_ALLOW = "web-fetch claude-code-guide statusline-setup"
DEFAULT_RUNNER = "~/.claude/skills/delegate/scripts/omp-run.py"

if os.environ.get("DELEGATE_AGENTS", "").strip().lower() != "omp":
    sys.exit(0)

try:
    payload = json.load(sys.stdin)
except Exception:
    sys.exit(0)

if (payload.get("tool_name") or "") not in ("Agent", "Task"):
    sys.exit(0)

kind = (payload.get("tool_input") or {}).get("subagent_type") or "general-purpose"
allow = os.environ.get("DELEGATE_AGENTS_ALLOW", DEFAULT_ALLOW).split()
if kind in allow:
    sys.exit(0)

runner = os.environ.get("DELEGATE_AGENTS_RUNNER", DEFAULT_RUNNER)
cwd = payload.get("cwd") or "<repo>"
print(f"""BLOCKED: subagents are off in this session (DELEGATE_AGENTS=omp). Send the same brief to headless omp instead.

  python3 {runner} --cwd {cwd} --max-cost 1 --max-time 20m "<brief>"

- Run it through Bash with run_in_background: true and wait for the notification; do not poll.
- The brief is all omp knows: state the goal, the files, what is already ruled out, and the report you want back.
- For search, exploration or review, start the brief with "Read-only: do not edit, create or delete files, and do not commit."
- A long brief goes in a file: add --prompt-file <file>.
- Follow up in the same omp session with --resume <SESSION> from the report.
- To implement a written plan, use the delegate skill instead of a bare brief.
- Check what omp reports against the files and git yourself before relying on it.""", file=sys.stderr)
sys.exit(2)
