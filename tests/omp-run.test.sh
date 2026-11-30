#!/usr/bin/env bash
# Tests for skills/delegate/scripts/omp-run.py, against a fake omp that records its
# arguments and replays a canned event stream.
#   tests/omp-run.test.sh
set -uo pipefail

RUN="$(cd "$(dirname "${BASH_SOURCE[0]}")/../skills/delegate/scripts" && pwd)/omp-run.py"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/repo/.claude" "$TMP/logs"
REPO="$TMP/repo"
ARGS="$TMP/args"

cat >"$TMP/bin/omp" <<'FAKE'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$OMP_ARGS"
cat >/dev/null
[ -n "${OMP_COMMIT:-}" ] && { echo x >>f.txt; git add f.txt; git commit -qm "feat: worker commit"; }
[ -n "${OMP_LEAVE:-}" ] && echo y >left.txt
echo '{"type":"session","id":"sess-1"}'
echo 'stray line'
echo '{"type":"message_end","message":{"role":"assistant","stopReason":"'"${OMP_STOP:-stop}"'","errorMessage":"'"${OMP_ERR:-}"'","usage":{"cost":{"total":0.25}},"content":[{"type":"text","text":"final report"}]}}'
exit "${OMP_RC:-0}"
FAKE
chmod +x "$TMP/bin/omp"

git -C "$REPO" init -q
git -C "$REPO" -c user.email=t@t -c user.name=t commit -q --allow-empty -m base
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
printf 'the brief\n' >"$TMP/brief.md"
printf 'DELEGATE_OMP_MODEL_JUDGEMENT="big/model"\n#DELEGATE_OMP_MODEL_MECHANICAL=no/no\n' >"$TMP/conf"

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
has() { case "$2" in *"$1"*) echo yes ;; *) echo no ;; esac; }

run() { # runner args -> report on stdout; exit code in $RC
    OUT=$(env -u OMP_WORKER_MODEL -u DELEGATE_OMP_MODEL_JUDGEMENT -u DELEGATE_OMP_MODEL_MECHANICAL \
        PATH="$TMP/bin:$PATH" OMP_ARGS="$ARGS" DELEGATE_AGENTS_CONF="$TMP/conf" \
        python3 "$RUN" --cwd "$REPO" --log-dir "$TMP/logs" "$@" 2>&1)
    RC=$?
}
arg_after() { grep -x -A1 -- "$1" "$ARGS" | tail -1; }
prompt() { awk -v n="$(grep -n -x -- "$REPO" "$ARGS" | head -1 | cut -d: -f1)" 'NR>n' "$ARGS" | grep -v -x -e '--resume' -e 'sess-1'; }

run --brief "$TMP/brief.md"
check "plain brief: exit 0"                     0 "$RC"
check "plain brief: prompt is the brief"        "the brief" "$(prompt)"
check "mechanical with no key: default model"   "opencode-go/deepseek-v4.1-flash" "$(arg_after --model)"
check "brief limits"                            "1 20m" "$(arg_after --max-cost) $(arg_after --max-time)"
check "report: session"                         yes "$(has 'SESSION: sess-1' "$OUT")"
check "report: cost and model"                  yes "$(has 'COST:    $0.2500 of $1 (opencode-go/deepseek-v4.1-flash)' "$OUT")"
check "report: no commits, clean"               yesyes "$(has 'COMMITS: none' "$OUT")$(has 'DIRTY:   nothing new' "$OUT")"
check "report: final message"                   yes "$(has 'final report' "$OUT")"
check "report: a stray line is an error line"   yes "$(has 'stray line' "$OUT")"

OUT=$(sleep 30 | { env -u OMP_WORKER_MODEL PATH="$TMP/bin:$PATH" OMP_ARGS="$ARGS" DELEGATE_AGENTS_CONF="$TMP/conf" \
    timeout 5 python3 "$RUN" --cwd "$REPO" --log-dir "$TMP/logs" --brief "$TMP/brief.md" 2>&1; echo "rc=$?"; })
check "an open stdin pipe does not hang omp"    yes "$(has 'rc=0' "$OUT")"

run --role judgement --brief "$TMP/brief.md"
check "judgement: model from the conf"          "big/model" "$(arg_after --model)"
OUT=$(PATH="$TMP/bin:$PATH" OMP_ARGS="$ARGS" DELEGATE_AGENTS_CONF="$TMP/conf" DELEGATE_OMP_MODEL_JUDGEMENT=env/model \
    python3 "$RUN" --cwd "$REPO" --log-dir "$TMP/logs" --role judgement --brief "$TMP/brief.md" 2>&1)
check "judgement: the environment beats the conf" "env/model" "$(arg_after --model)"
run --role judgement --model x/y --brief "$TMP/brief.md"
check "--model beats the role"                  "x/y" "$(arg_after --model)"
run --prompt-file "$TMP/brief.md" extra words
check "--prompt-file still works, extra text follows" "the brief

extra words" "$(prompt)"

run --read-only --brief "$TMP/brief.md"
check "read-only line leads the brief" "Read-only: do not edit, create or delete files, and do not commit.

the brief" "$(prompt)"

printf 'Never read .env\n' >"$REPO/.claude/helper-brief.md"
run --read-only --brief "$TMP/brief.md"
check "repo brief leads everything" "Never read .env

Read-only: do not edit, create or delete files, and do not commit.

the brief" "$(prompt)"
run --no-repo-brief --brief "$TMP/brief.md"
check "--no-repo-brief skips it"                "the brief" "$(prompt)"
run --resume sess-1 --brief "$TMP/brief.md"
check "resume: no repo brief again"             "the brief" "$(prompt)"
check "resume: session passed, resume limits"   "sess-1 30m" "$(arg_after --resume) $(arg_after --max-time)"
rm "$REPO/.claude/helper-brief.md"

printf 'plan\n' >"$REPO/plan.md"
run --plan plan.md --verify "make test" one review round
check "plan: orchestrate prompt" "Load skill://orchestrate-omp and follow it exactly. Plan: plan.md. Verify command: make test.

one review round" "$(prompt)"
check "plan: orchestrate limits"                "3 60m" "$(arg_after --max-cost) $(arg_after --max-time)"
run --plan plan.md --max-cost 5
check "plan: an explicit limit wins"            "5" "$(arg_after --max-cost)"
run --plan plan.md --direct
check "direct: worker brief then the task"      yesyes "$(has 'Commit only your files' "$(prompt)")$(has 'Implement the plan at plan.md.' "$(prompt)")"
check "direct: limits"                          "1 20m" "$(arg_after --max-cost) $(arg_after --max-time)"
run --plan missing.md
check "a missing plan is a usage error"         2 "$RC"
rm "$REPO/plan.md"

OMP_COMMIT=1 OMP_LEAVE=1 run --read-only --brief "$TMP/brief.md"
check "report: the commit and its file"         yes "$(has 'feat: worker commit' "$OUT")"
check "report: file changed through bash shows" yes "$(has 'f.txt' "$OUT")"
check "report: leftovers"                       yes "$(has '?? left.txt' "$OUT")"
check "report: a read-only helper that commits is flagged" yes "$(has 'WARNING: a read-only helper committed' "$OUT")"

echo z >"$REPO/old.txt"
OMP_LEAVE=1 run --brief "$TMP/brief.md"
check "report: dirt from before the run is only counted" "no yes" "$(has 'old.txt' "$OUT") $(has 'entries were dirty before the run' "$OUT")"

OMP_RC=3 run --brief "$TMP/brief.md"
check "cost limit: exit 3"                      3 "$RC"
OMP_RC=1 run --brief "$TMP/brief.md"
check "helper error: exit 1"                    1 "$RC"
run
check "no brief: exit 2"                        2 "$RC"

run --max-time 40 --brief "$TMP/brief.md"
check "a bare --max-time is a usage error"      "2 yes" "$RC $(has 'needs a unit' "$OUT")"
run --max-time 90s --brief "$TMP/brief.md"
check "--max-time with a unit passes through"   "0 90s" "$RC $(arg_after --max-time)"
check "report: time against the limit"          yes "$(has 'of 90s limit' "$OUT")"
OMP_STOP=toolUse run --brief "$TMP/brief.md"
check "exit 0 but cut mid tool call is not ok"  "1 no" "$RC $(has 'STATUS:  ok' "$OUT")"
OMP_STOP=aborted OMP_ERR="Deadline exceeded" OMP_RC=1 run --brief "$TMP/brief.md"
check "deadline: exit 4, named as the time limit" "4 yes yes" "$RC $(has 'time limit hit' "$OUT") $(has 'not a provider fault' "$OUT")"
OMP_STOP=toolUse run --max-time 1s --brief "$TMP/brief.md"
check "cut at the limit with exit 0: exit 4"    4 "$RC"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
