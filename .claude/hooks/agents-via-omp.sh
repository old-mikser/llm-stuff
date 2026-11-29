#!/usr/bin/env python3
# PreToolUse hook (Agent): while DELEGATE_AGENTS=omp is set in agents-via-omp.conf,
# denies subagent dispatch and points Claude at the headless omp runner instead.
# As a SessionStart hook it names the helper type and the model for each role, so
# skills and notes can say "judgement helper" and never name a tool or a model.
import json, os, sys
from pathlib import Path

DEFAULT_ALLOW = "web-fetch claude-code-guide statusline-setup"
DEFAULT_RUNNER = "~/.claude/skills/delegate/scripts/omp-run.py"
KEYS = (
    "DELEGATE_AGENTS", "DELEGATE_AGENTS_ALLOW", "DELEGATE_AGENTS_RUNNER",
    "DELEGATE_OMP_MODEL_JUDGEMENT", "DELEGATE_OMP_MODEL_MECHANICAL",
    "DELEGATE_CLAUDE_MODEL_JUDGEMENT", "DELEGATE_CLAUDE_MODEL_MECHANICAL",
)
ROLES = "judgement = plan writers and reviewers; mechanical = edits by a clear spec, and lookups"
WHEN = ("A dig that needs more than about 5 reads of logs, a database or a chain goes to a helper, "
        "read-only: keep the conclusions, and check its report against the files and git.")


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
    for key in KEYS:
        if key in os.environ:
            conf[key] = os.environ[key]
    return conf


conf = settings()
omp = conf.get("DELEGATE_AGENTS", "").strip().lower() == "omp"

try:
    payload = json.load(sys.stdin)
except Exception:
    sys.exit(0)

allow = conf.get("DELEGATE_AGENTS_ALLOW", DEFAULT_ALLOW).split()
runner = conf.get("DELEGATE_AGENTS_RUNNER", DEFAULT_RUNNER)
cwd = payload.get("cwd") or "<repo>"


def omp_model(role):
    name = conf.get(f"DELEGATE_OMP_MODEL_{role}", "").strip()
    return f"--model {name}" if name else "the runner default (no --model)"


omp_models = f"Model by role: judgement = {omp_model('JUDGEMENT')}; mechanical = {omp_model('MECHANICAL')}."

if payload.get("hook_event_name") == "SessionStart":
    if omp:
        print(f"""Helpers in this session are headless omp workers. An Agent call is denied, except these types: {" ".join(allow) or "none"}.
To use a helper, write the brief to a file, then run through Bash with run_in_background: true:
  python3 {runner} --cwd {cwd} --max-cost 1 --max-time 20m --prompt-file <file>
{omp_models}
Roles: {ROLES}.
{WHEN}
To implement a written plan, use the delegate skill.""")
    else:
        judgement = conf.get("DELEGATE_CLAUDE_MODEL_JUDGEMENT", "").strip() or "opus"
        mechanical = conf.get("DELEGATE_CLAUDE_MODEL_MECHANICAL", "").strip() or "sonnet"
        print(f"""Helpers in this session are Claude subagents (the Agent tool). Pass `model` on every Agent call: judgement = {judgement}; mechanical = {mechanical}.
Roles: {ROLES}.
{WHEN}""")
    sys.exit(0)

if not omp or (payload.get("tool_name") or "") not in ("Agent", "Task"):
    sys.exit(0)

kind = (payload.get("tool_input") or {}).get("subagent_type") or "general-purpose"
if kind in allow:
    sys.exit(0)

print(f"""BLOCKED: subagents are switched off (DELEGATE_AGENTS=omp). Send the same brief to headless omp instead.

  python3 {runner} --cwd {cwd} --max-cost 1 --max-time 20m "<brief>"

- {omp_models}
- Run it through Bash with run_in_background: true and wait for the notification; do not poll.
- The brief is all omp knows: state the goal, the files, what is already ruled out, and the report you want back.
- For search, exploration or review, start the brief with "Read-only: do not edit, create or delete files, and do not commit."
- A long brief goes in a file: add --prompt-file <file>.
- Follow up in the same omp session with --resume <SESSION> from the report.
- To implement a written plan, use the delegate skill instead of a bare brief.
- Check what omp reports against the files and git yourself before relying on it.""", file=sys.stderr)
sys.exit(2)
