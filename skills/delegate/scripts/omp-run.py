#!/usr/bin/env python3
"""Run one omp (oh-my-pi) helper turn non-interactively and print a compact report.

Usage:
  omp-run.py --cwd DIR --brief FILE [--role judgement|mechanical] [--read-only]
  omp-run.py --cwd DIR --plan FILE [--verify CMD] [--direct] [EXTRA...]
  omp-run.py --cwd DIR --resume SESSION --brief FILE

The model comes from the role, read from agents-via-omp.conf (the environment wins).
A repo's .claude/helper-brief.md is put in front of every new brief. The report is
SESSION, STATUS, COST, BASE, COMMITS, DIRTY (new since the run began), LOG and the
helper's final message;
the full JSONL event stream is saved to the log dir.
Exit code: 0 ok, 1 helper error/abort, 2 usage error, 3 cost limit hit, 4 time limit hit.
"""
import argparse, json, os, re, subprocess, sys, time
from pathlib import Path

DEFAULT_MODEL = "opencode-go/deepseek-v4.1-flash"
CONF = "~/.claude/hooks/agents-via-omp.conf"
REPO_BRIEF = ".claude/helper-brief.md"
WORKER_BRIEF = Path(__file__).resolve().parent.parent / "omp" / "orchestrate-omp" / "subagent-brief.md"
READ_ONLY = "Read-only: do not edit, create or delete files, and do not commit."
LIMITS = {"brief": ("1", "20m"), "direct": ("1", "20m"), "orchestrate": ("3", "60m"), "resume": ("1", "30m")}
MAX_LINES = 40


def conf_value(key):
    """A key from the environment, else from agents-via-omp.conf, else ''."""
    if key in os.environ:
        return os.environ[key].strip()
    path = Path(os.environ.get("DELEGATE_AGENTS_CONF", CONF)).expanduser()
    try:
        lines = path.read_text().splitlines()
    except OSError:
        return ""
    for line in lines:
        name, eq, value = line.partition("=")
        if eq and name.strip() == key:
            return value.strip().strip("\"'")
    return ""


def pick_model(explicit, role):
    if explicit:
        return explicit
    return (conf_value(f"DELEGATE_OMP_MODEL_{role.upper()}")
            or os.environ.get("OMP_WORKER_MODEL") or DEFAULT_MODEL)


def limit_seconds(value):
    """'40m' -> 2400.0. A bare number is None: omp would read it as seconds."""
    m = re.fullmatch(r"(\d+(?:\.\d+)?)([smh])", value.strip())
    return float(m.group(1)) * {"s": 1, "m": 60, "h": 3600}[m.group(2)] if m else None


def git(cwd, *args):
    try:
        r = subprocess.run(["git", "-C", str(cwd), *args], capture_output=True, text=True, timeout=30)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return r.stdout.strip() if r.returncode == 0 else None


def capped(text):
    lines = text.splitlines()
    if len(lines) > MAX_LINES:
        lines = lines[:MAX_LINES] + [f"... {len(lines) - MAX_LINES} more lines"]
    return "\n  ".join(lines)


def build_prompt(a, cwd):
    """Returns (prompt text, kind of run)."""
    extra = " ".join(a.prompt).strip()
    parts = []
    kind = "resume" if a.resume else "brief"
    repo_brief = cwd / REPO_BRIEF
    if not a.resume and not a.no_repo_brief and repo_brief.is_file():
        parts.append(repo_brief.read_text().strip())
    if a.read_only:
        parts.append(READ_ONLY)
    if a.plan:
        plan = Path(a.plan)
        if not (plan if plan.is_absolute() else cwd / plan).is_file():
            print(f"error: no plan at {a.plan}", file=sys.stderr)
            sys.exit(2)
        verify = f" Verify command: {a.verify}." if a.verify else ""
        if a.direct:
            kind = "direct"
            parts.append(WORKER_BRIEF.read_text().strip())
            parts.append(f"Implement the plan at {a.plan}.{verify} Report commits, the test result and deviations.")
        else:
            kind = "orchestrate"
            parts.append(f"Load skill://orchestrate-omp and follow it exactly. Plan: {a.plan}.{verify}")
    if a.brief:
        parts.append(Path(a.brief).read_text().strip())
    if extra:
        parts.append(extra)
    return "\n\n".join(p for p in parts if p), kind


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cwd", required=True)
    ap.add_argument("--brief", "--prompt-file", dest="brief", help="file holding the brief")
    ap.add_argument("--plan", help="plan file to implement through the orchestrate-omp skill")
    ap.add_argument("--direct", action="store_true", help="with --plan: one worker, no orchestrator")
    ap.add_argument("--verify", help="with --plan: the repo's build, test and lint command")
    ap.add_argument("--role", choices=("judgement", "mechanical"), default="mechanical")
    ap.add_argument("--read-only", action="store_true")
    ap.add_argument("--no-repo-brief", action="store_true")
    ap.add_argument("--resume", help="omp session id to continue")
    ap.add_argument("--model", help="overrides the role's model")
    ap.add_argument("--max-cost")
    ap.add_argument("--max-time")
    ap.add_argument("--approval-mode", default="yolo")
    ap.add_argument("--thinking", default=None)
    ap.add_argument("--log-dir", default=None)
    ap.add_argument("prompt", nargs="*")
    a = ap.parse_args()

    cwd = Path(a.cwd).resolve()
    text, kind = build_prompt(a, cwd)
    if not text:
        print("error: no brief", file=sys.stderr)
        sys.exit(2)
    max_cost = a.max_cost or LIMITS[kind][0]
    max_time = a.max_time or LIMITS[kind][1]
    max_time_s = limit_seconds(max_time)
    if max_time_s is None:
        print(f"error: --max-time {max_time!r} needs a unit (40m, 90s, 1h); "
              "omp reads a bare number as seconds", file=sys.stderr)
        sys.exit(2)
    model = pick_model(a.model, a.role)

    log_dir = Path(a.log_dir or Path.home() / ".cache" / "omp-runs" / cwd.name)
    log_dir.mkdir(parents=True, exist_ok=True)
    log = log_dir / f"{time.strftime('%Y%m%d-%H%M%S')}-{os.getpid()}.jsonl"

    cmd = ["omp", "-p", "--mode", "json", "--model", model,
           "--approval-mode", a.approval_mode, "--max-cost", str(max_cost),
           "--max-time", max_time, "--no-title", "--cwd", str(cwd)]
    if a.thinking:
        cmd += ["--thinking", a.thinking]
    if a.resume:
        cmd += ["--resume", a.resume]
    cmd.append(text)

    base = git(cwd, "rev-parse", "HEAD")
    dirty_before = set((git(cwd, "status", "--short") or "").splitlines())
    session = None; cost = 0.0; final = ""; stop = None; errors = []
    started = time.monotonic()
    with open(log, "w") as lf:
        p = subprocess.Popen(cmd, cwd=cwd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT, text=True)
        for line in p.stdout:
            lf.write(line)
            lf.flush()
            try:
                ev = json.loads(line)
            except json.JSONDecodeError:
                if line.strip():
                    errors.append(line.strip())
                continue
            if not isinstance(ev, dict):
                continue
            t = ev.get("type")
            if t == "session":
                session = ev.get("id")
            elif t == "message_end":
                m = ev.get("message", {})
                if m.get("role") != "assistant":
                    continue
                cost += ((m.get("usage") or {}).get("cost") or {}).get("total", 0) or 0
                stop = m.get("stopReason", stop)
                if m.get("errorMessage"):
                    errors.append(m["errorMessage"])
                txt = [c.get("text", "") for c in m.get("content", []) if c.get("type") == "text"]
                if txt:
                    final = "\n".join(txt).strip()
        rc = p.wait()
    elapsed = time.monotonic() - started

    # A run the time limit cuts mid tool call can exit 0 with stop=toolUse.
    timed_out = (any("Deadline exceeded" in e for e in errors) or elapsed >= max_time_s - 2) and stop != "stop"
    if rc == 0 and stop == "stop":
        status = "ok"
    elif timed_out:
        status = f"time limit hit, partial work (exit={rc} stop={stop})"
    else:
        status = f"exit={rc} stop={stop}"
    print(f"SESSION: {session}")
    print(f"STATUS:  {status}")
    print(f"TIME:    {elapsed:.0f}s of {max_time} limit")
    if timed_out:
        print("NOTE:    'Deadline exceeded' is this run's --max-time, not a provider fault. "
              "Resume the session with a longer --max-time.")
    print(f"COST:    ${cost:.4f} of ${max_cost} ({model})")
    if base:
        commits = git(cwd, "log", "--oneline", "--stat", "--format=%h %s", f"{base}..HEAD") or ""
        dirty = [l for l in (git(cwd, "status", "--short") or "").splitlines() if l not in dirty_before]
        older = f" ({len(dirty_before)} entries were dirty before the run)" if dirty_before else ""
        print(f"BASE:    {base[:12]}")
        print("COMMITS: " + (capped(commits) if commits else "none"))
        print("DIRTY:   " + (capped("\n".join(dirty)) if dirty else "nothing new") + older)
        if a.read_only and commits:
            print("WARNING: a read-only helper committed")
    print(f"LOG:     {log}")
    if errors:
        print("ERRORS:\n  " + "\n  ".join(errors[-5:]))
    print("---- helper final message ----")
    print(final or "(none)")
    sys.exit(0 if status == "ok" else 3 if rc == 3 else 4 if timed_out else 1)


if __name__ == "__main__":
    main()
