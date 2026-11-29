#!/usr/bin/env python3
# Helpers hook: SessionStart says what a helper is in this session, PreToolUse (Agent)
# holds every dispatch to it. The switch and the models live in agents-via-omp.conf.
#   DELEGATE_AGENTS=omp  an Agent call is denied and pointed at the headless omp runner
#   otherwise            an Agent call gets the role's model and the repo's helper brief
import json, os, sys
from pathlib import Path

DEFAULT_ALLOW = "web-fetch claude-code-guide statusline-setup"
DEFAULT_RUNNER = "~/.claude/skills/delegate/scripts/omp-run.py"
REPO_BRIEF = ".claude/helper-brief.md"
BRIEF_MARK = "[repo helper brief]"
KEYS = (
    "DELEGATE_AGENTS", "DELEGATE_AGENTS_ALLOW", "DELEGATE_AGENTS_RUNNER",
    "DELEGATE_CLAUDE_MODEL_JUDGEMENT", "DELEGATE_CLAUDE_MODEL_MECHANICAL",
    "DELEGATE_CLAUDE_MODEL_ASK",
)
ROLES = "judgement = plan writers and reviewers; mechanical = edits by a clear spec, and lookups"
WHEN = ("A dig that needs more than about 5 reads of logs, a database or a chain goes to a helper, "
        "read-only: keep the conclusions, and check its report against the files and git.")
SKILL = "Before the first helper of a session, load the delegate skill: it holds the command and the rules."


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
judgement = conf.get("DELEGATE_CLAUDE_MODEL_JUDGEMENT", "").strip() or "opus"
mechanical = conf.get("DELEGATE_CLAUDE_MODEL_MECHANICAL", "").strip() or "sonnet"
ask_models = conf.get("DELEGATE_CLAUDE_MODEL_ASK", "fable").lower().split()

if payload.get("hook_event_name") == "SessionStart":
    if omp:
        print(f"""Helpers in this session are headless omp workers. An Agent call is denied, except these types: {" ".join(allow) or "none"}.
{WHEN}
{SKILL}""")
    else:
        print(f"""Helpers in this session are Claude subagents (the Agent tool). Pass `model` on every Agent call: judgement = {judgement}; mechanical = {mechanical}. A call without one runs as judgement.
Roles: {ROLES}.
{WHEN}
{SKILL}""")
    sys.exit(0)

if (payload.get("tool_name") or "") not in ("Agent", "Task"):
    sys.exit(0)

tool_input = payload.get("tool_input") or {}
kind = tool_input.get("subagent_type") or "general-purpose"
if kind in allow:
    sys.exit(0)

if omp:
    print(f"""BLOCKED: helpers in this session are omp workers (DELEGATE_AGENTS=omp). Write the same brief to a file and run it through Bash with run_in_background: true:

  python3 {runner} --cwd {cwd} --role <judgement|mechanical> [--read-only] --brief <file>

The delegate skill holds the rules, and the form that implements a written plan.""", file=sys.stderr)
    sys.exit(2)


def decide(decision, reason, **extra):
    print(json.dumps({"hookSpecificOutput": {
        "hookEventName": "PreToolUse", "permissionDecision": decision,
        "permissionDecisionReason": reason, **extra}}))
    sys.exit(0)


model = str(tool_input.get("model") or "").strip()
if kind == "fork":
    decide("ask", "A fork copies this whole session and runs on its model; a fresh helper with its own brief is the default.")
if any(name in model.lower() for name in ask_models):
    decide("ask", f"A {model} helper needs the operator's permit.")

updated = dict(tool_input)
note = {}
if not model:
    updated["model"] = judgement
    note["additionalContext"] = f"Helpers hook: no model was passed, so this helper runs as judgement ({judgement})."
prompt = tool_input.get("prompt")
if isinstance(prompt, str) and BRIEF_MARK not in prompt and cwd != "<repo>":
    try:
        brief = (Path(cwd) / REPO_BRIEF).read_text().strip()
    except OSError:
        brief = ""
    if brief:
        updated["prompt"] = f"{BRIEF_MARK}\n{brief}\n\n{prompt}"
if updated != tool_input:
    decide("allow", "helpers hook", updatedInput=updated, **note)
sys.exit(0)
