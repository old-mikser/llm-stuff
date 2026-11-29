#!/usr/bin/env bash
# Tests for agents-via-omp.sh. Feeds the hook Agent payloads and records the verdict.
#   tests/agents-via-omp.test.sh
set -uo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.claude/hooks" && pwd)/agents-via-omp.sh"

# The hook reads agents-via-omp.conf from its own directory, so run a copy from a
# directory this test owns.
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cp "$SRC" "$TMP/agents-via-omp.sh"
HOOK="$TMP/agents-via-omp.sh"
CONF="$TMP/agents-via-omp.conf"

pass=0
fail=0

check() {
    local name="$1" want="$2" got="$3"
    if [ "$want" = "$got" ]; then
        pass=$((pass + 1))
        printf 'ok   %s\n' "$name"
    else
        fail=$((fail + 1))
        printf 'FAIL %s\n       want: %s\n       got:  %s\n' "$name" "$want" "$got"
    fi
}

payload() { # tool_name [subagent_type]
    python3 - "$@" <<'EOF'
import json, sys
inp = {"description": "d", "prompt": "p"}
if len(sys.argv) > 2:
    inp["subagent_type"] = sys.argv[2]
print(json.dumps({"tool_name": sys.argv[1], "cwd": "/work/repo", "tool_input": inp}))
EOF
}

verdict() { # mode tool_name [subagent_type] -> allow | block
    local mode="$1" rc
    shift
    payload "$@" | env -u DELEGATE_AGENTS_ALLOW -u DELEGATE_AGENTS_RUNNER \
        DELEGATE_AGENTS="$mode" python3 "$HOOK" >/dev/null 2>&1
    rc=${PIPESTATUS[1]}
    [ "$rc" -eq 2 ] && echo block || echo allow
}

check "switch unset: Agent runs"          allow "$(verdict '' Agent general-purpose)"
check "other value: Agent runs"           allow "$(verdict claude Agent general-purpose)"
check "omp: general-purpose"              block "$(verdict omp Agent general-purpose)"
check "omp: no subagent_type"             block "$(verdict omp Agent)"
check "omp: Explore"                      block "$(verdict omp Agent Explore)"
check "omp: fork"                         block "$(verdict omp Agent fork)"
check "omp: legacy Task name"             block "$(verdict omp Task general-purpose)"
check "omp: value is case-insensitive"    block "$(verdict OMP Agent Plan)"
check "omp: web-fetch stays"              allow "$(verdict omp Agent web-fetch)"
check "omp: claude-code-guide stays"      allow "$(verdict omp Agent claude-code-guide)"
check "omp: statusline-setup stays"       allow "$(verdict omp Agent statusline-setup)"
check "omp: other tools untouched"        allow "$(verdict omp Bash)"

got=$(payload Agent Explore | DELEGATE_AGENTS=omp DELEGATE_AGENTS_ALLOW="Explore" python3 "$HOOK" >/dev/null 2>&1; echo $?)
check "custom allow list lets Explore through" 0 "$got"
got=$(payload Agent web-fetch | DELEGATE_AGENTS=omp DELEGATE_AGENTS_ALLOW="" python3 "$HOOK" >/dev/null 2>&1; echo $?)
check "empty allow list blocks web-fetch" 2 "$got"

msg=$(payload Agent Explore | env -u DELEGATE_AGENTS_RUNNER DELEGATE_AGENTS=omp python3 "$HOOK" 2>&1 >/dev/null)
case "$msg" in *"omp-run.py --cwd /work/repo"*) got=yes ;; *) got=no ;; esac
check "message names the runner and the session cwd" yes "$got"
msg=$(payload Agent Explore | DELEGATE_AGENTS=omp DELEGATE_AGENTS_RUNNER=/opt/run.py python3 "$HOOK" 2>&1 >/dev/null)
case "$msg" in *"python3 /opt/run.py"*) got=yes ;; *) got=no ;; esac
check "runner path is overridable" yes "$got"

got=$(printf 'not json' | DELEGATE_AGENTS=omp python3 "$HOOK" >/dev/null 2>&1; echo $?)
check "garbage payload fails open" 0 "$got"

from_conf() { # conf-text tool_name [subagent_type] -> allow | block, no env set
    local rc
    printf '%s\n' "$1" >"$CONF"
    shift
    payload "$@" | env -u DELEGATE_AGENTS -u DELEGATE_AGENTS_ALLOW -u DELEGATE_AGENTS_RUNNER \
        python3 "$HOOK" >/dev/null 2>&1
    rc=${PIPESTATUS[1]}
    rm -f "$CONF"
    [ "$rc" -eq 2 ] && echo block || echo allow
}

check "conf: omp turns it on"            block "$(from_conf 'DELEGATE_AGENTS=omp' Agent Explore)"
check "conf: off leaves subagents"       allow "$(from_conf 'DELEGATE_AGENTS=off' Agent Explore)"
check "conf: quoted value"               block "$(from_conf 'DELEGATE_AGENTS="omp"' Agent Explore)"
check "conf: commented line is ignored"  allow "$(from_conf '#DELEGATE_AGENTS=omp' Agent Explore)"
check "conf: allow list from the file"   allow "$(from_conf "$(printf 'DELEGATE_AGENTS=omp\nDELEGATE_AGENTS_ALLOW="Explore Plan"')" Agent Explore)"
check "conf: allow list replaces default" block "$(from_conf "$(printf 'DELEGATE_AGENTS=omp\nDELEGATE_AGENTS_ALLOW="Explore"')" Agent web-fetch)"

echo 'DELEGATE_AGENTS=omp' >"$CONF"
got=$(payload Agent Explore | DELEGATE_AGENTS=off python3 "$HOOK" >/dev/null 2>&1; echo $?)
check "environment off beats conf omp" 0 "$got"
echo 'DELEGATE_AGENTS=off' >"$CONF"
got=$(payload Agent Explore | DELEGATE_AGENTS=omp python3 "$HOOK" >/dev/null 2>&1; echo $?)
check "environment omp beats conf off" 2 "$got"
rm -f "$CONF"

start='{"hook_event_name": "SessionStart", "cwd": "/work/repo", "source": "startup"}'
out=$(printf '%s' "$start" | env -u DELEGATE_AGENTS_ALLOW -u DELEGATE_AGENTS_RUNNER DELEGATE_AGENTS=omp python3 "$HOOK" 2>/dev/null; echo "rc=$?")
case "$out" in *"omp-run.py --cwd /work/repo"*"rc=0") got=yes ;; *) got=no ;; esac
check "session start, omp: states the switch and the runner" yes "$got"
case "$out" in *"web-fetch claude-code-guide statusline-setup"*) got=yes ;; *) got=no ;; esac
check "session start, omp: names the types that still run" yes "$got"
case "$out" in *"judgement = the runner default"*) got=yes ;; *) got=no ;; esac
check "session start, omp: no model key means the runner default" yes "$got"
out=$(printf '%s' "$start" | DELEGATE_AGENTS=omp DELEGATE_OMP_MODEL_JUDGEMENT=big/model python3 "$HOOK" 2>/dev/null)
case "$out" in *"judgement = --model big/model; mechanical = the runner default"*) got=yes ;; *) got=no ;; esac
check "session start, omp: a role model comes from its key" yes "$got"
out=$(printf '%s' "$start" | env -u DELEGATE_CLAUDE_MODEL_JUDGEMENT -u DELEGATE_CLAUDE_MODEL_MECHANICAL DELEGATE_AGENTS=off python3 "$HOOK" 2>/dev/null; echo "rc=$?")
case "$out" in *"Claude subagents"*"judgement = opus; mechanical = sonnet"*"rc=0") got=yes ;; *) got=no ;; esac
check "session start, off: subagents with a model for each role" yes "$got"
case "$out" in *"omp"*) got=yes ;; *) got=no ;; esac
check "session start, off: omp is not named" no "$got"
msg=$(payload Agent Explore | DELEGATE_AGENTS=omp DELEGATE_OMP_MODEL_MECHANICAL=small/model python3 "$HOOK" 2>&1 >/dev/null)
case "$msg" in *"mechanical = --model small/model"*) got=yes ;; *) got=no ;; esac
check "denial names the model for each role" yes "$got"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
