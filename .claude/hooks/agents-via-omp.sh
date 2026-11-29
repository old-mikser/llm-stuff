#!/usr/bin/env python3
# PreToolUse hook (Agent): while DELEGATE_AGENTS=omp is set in agents-via-omp.conf,
# denies subagent dispatch and points Claude at the headless omp runner instead.
# As a SessionStart hook it states the switch up front, so the first brief is
# written for omp instead of for a subagent that gets denied.
import json, os, sys
from pathlib import Path

DEFAULT_ALLOW = "web-fetch claude-code-guide statusline-setup"
DEFAULT_RUNNER = "~/.claude/skills/delegate/scripts/omp-run.py"


def settings():
    """Keys from agents-via-omp.conf beside this script; the environment wins."""
    conf = {}
    try:
        text = (Path(__file__).resolve().parent / "agents-via-omp.conf").read_text()
    except OSError:
        text = ""
    for line in text.splitlines():
        key, eq, value = line.partition("=")
        if eq and not key.lstrip().startswith("#"):
            conf[key.strip()] = value.strip().strip("\"'")
    for key in ("DELEGATE_AGENTS", "DELEGATE_AGENTS_ALLOW", "DELEGATE_AGENTS_RUNNER"):
        if key in os.environ:
            conf[key] = os.environ[key]
    return conf


conf = settings()
if conf.get("DELEGATE_AGENTS", "").strip().lower() != "omp":
    sys.exit(0)

try:
    payload = json.load(sys.stdin)
except Exception:
    sys.exit(0)

allow = conf.get("DELEGATE_AGENTS_ALLOW", DEFAULT_ALLOW).split()
runner = conf.get("DELEGATE_AGENTS_RUNNER", DEFAULT_RUNNER)
cwd = payload.get("cwd") or "<repo>"

if payload.get("hook_event_name") == "SessionStart":
    print(f"""Subagents are switched off in this session (DELEGATE_AGENTS=omp). An Agent call is denied, except these types: {" ".join(allow) or "none"}.
Delegated work goes to headless omp. Write the brief to a file, then run through Bash with run_in_background: true:
  python3 {runner} --cwd {cwd} --max-cost 1 --max-time 20m --prompt-file <file>
To implement a written plan, use the delegate skill.""")
    sys.exit(0)

if (payload.get("tool_name") or "") not in ("Agent", "Task"):
    sys.exit(0)

kind = (payload.get("tool_input") or {}).get("subagent_type") or "general-purpose"
if kind in allow:
    sys.exit(0)

print(f"""BLOCKED: subagents are switched off (DELEGATE_AGENTS=omp). Send the same brief to headless omp instead.

  python3 {runner} --cwd {cwd} --max-cost 1 --max-time 20m "<brief>"

- Run it through Bash with run_in_background: true and wait for the notification; do not poll.
- The brief is all omp knows: state the goal, the files, what is already ruled out, and the report you want back.
- For search, exploration or review, start the brief with "Read-only: do not edit, create or delete files, and do not commit."
- A long brief goes in a file: add --prompt-file <file>.
- Follow up in the same omp session with --resume <SESSION> from the report.
- To implement a written plan, use the delegate skill instead of a bare brief.
- Check what omp reports against the files and git yourself before relying on it.""", file=sys.stderr)
sys.exit(2)
