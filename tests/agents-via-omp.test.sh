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
case "$out" in *"omp workers"*"rc=0") got=yes ;; *) got=no ;; esac
check "session start, omp: states the switch" yes "$got"
case "$out" in *"delegate skill"*) got=yes ;; *) got=no ;; esac
check "session start, omp: does not send Claude to the user-invoked skill" no "$got"
case "$out" in *"web-fetch claude-code-guide statusline-setup"*) got=yes ;; *) got=no ;; esac
check "session start, omp: names the types that still run" yes "$got"
case "$out" in *"--model"*|*"sonnet"*) got=yes ;; *) got=no ;; esac
check "session start, omp: no model is named" no "$got"
out=$(printf '%s' "$start" | env -u DELEGATE_CLAUDE_MODEL_JUDGEMENT -u DELEGATE_CLAUDE_MODEL_MECHANICAL DELEGATE_AGENTS=off python3 "$HOOK" 2>/dev/null; echo "rc=$?")
case "$out" in *"Claude subagents"*"judgement = opus; mechanical = sonnet"*"rc=0") got=yes ;; *) got=no ;; esac
check "session start, off: subagents with a model for each role" yes "$got"
case "$out" in *"delegate skill"*) got=yes ;; *) got=no ;; esac
check "session start, off: does not send Claude to the user-invoked skill" no "$got"
case "$out" in *"omp"*) got=yes ;; *) got=no ;; esac
check "session start, off: omp is not named" no "$got"
msg=$(payload Agent Explore | DELEGATE_AGENTS=omp python3 "$HOOK" 2>&1 >/dev/null)
case "$msg" in *"--role <judgement|mechanical>"*"--brief <file>"*) got=yes ;; *) got=no ;; esac
check "denial gives the role and brief form" yes "$got"
case "$msg" in *"delegate skill"*) got=yes ;; *) got=no ;; esac
check "denial does not send Claude to the user-invoked skill" no "$got"

# Switch off: the hook holds a subagent dispatch to the role's model and the repo brief.
REPO="$TMP/repo"
mkdir -p "$REPO/.claude"

agent() { # json-of-tool_input [cwd] -> hook stdout, switch off
    python3 -c 'import json,sys; print(json.dumps({"tool_name":"Agent","cwd":sys.argv[2],"tool_input":json.loads(sys.argv[1])}))' "$1" "${2:-$REPO}" \
        | env -u DELEGATE_CLAUDE_MODEL_JUDGEMENT -u DELEGATE_CLAUDE_MODEL_ASK DELEGATE_AGENTS=off python3 "$HOOK" 2>/dev/null
}
field() { # dotted.path -> value from hook JSON on stdin, or "-" when there is no output
    python3 -c '
import json, sys
text = sys.stdin.read().strip()
if not text:
    print("-"); sys.exit()
v = json.loads(text)["hookSpecificOutput"]
for k in sys.argv[1].split("."):
    v = v.get(k, "-") if isinstance(v, dict) else "-"
print(v)' "$1"
}

check "off: a model and no repo brief pass untouched" "-" "$(agent '{"prompt":"p","model":"sonnet"}' | field permissionDecision)"
out=$(agent '{"prompt":"p","description":"d"}')
check "off: a missing model becomes judgement"  opus  "$(printf '%s' "$out" | field updatedInput.model)"
check "off: the rewrite is an allow"            allow "$(printf '%s' "$out" | field permissionDecision)"
check "off: the rewrite keeps the other fields" d     "$(printf '%s' "$out" | field updatedInput.description)"
case "$(printf '%s' "$out" | field additionalContext)" in *"judgement (opus)"*) got=yes ;; *) got=no ;; esac
check "off: the rewrite tells Claude the model"  yes "$got"
out=$(payload Agent web-fetch | DELEGATE_AGENTS=off python3 "$HOOK" 2>/dev/null)
check "off: an allowed type is left alone" "" "$out"
check "off: a fable helper asks the user" ask "$(agent '{"prompt":"p","model":"fable"}' | field permissionDecision)"
check "off: a full fable id asks too"     ask "$(agent '{"prompt":"p","model":"claude-fable-5-2"}' | field permissionDecision)"
check "off: a fork asks the user"         ask "$(agent '{"prompt":"p","subagent_type":"fork"}' | field permissionDecision)"

printf 'Never read .env\n' >"$REPO/.claude/helper-brief.md"
out=$(agent '{"prompt":"dig","model":"sonnet"}')
check "off: the repo brief leads the prompt" "[repo helper brief]
Never read .env

dig" "$(printf '%s' "$out" | field updatedInput.prompt)"
check "off: the given model is kept"         sonnet "$(printf '%s' "$out" | field updatedInput.model)"
check "off: a brief alone adds no note"      "-" "$(printf '%s' "$out" | field additionalContext)"
out=$(agent '{"prompt":"[repo helper brief]\nNever read .env\n\ndig","model":"sonnet"}')
check "off: a prompt that carries the brief is not doubled" "" "$out"
rm "$REPO/.claude/helper-brief.md"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
