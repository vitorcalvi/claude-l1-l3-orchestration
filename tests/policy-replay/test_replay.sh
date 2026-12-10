#!/bin/bash
set -eu

SCRIPT_DIR=$( (unset CDPATH; cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd) )
ROOT_DIR=$( (unset CDPATH; cd -- "${SCRIPT_DIR}/../.." && pwd) )
HOOK_DIR="${HOME}/.claude/hooks"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/policy-replay.XXXXXX") || exit 1
trap 'rm -rf "${TMP}"' EXIT

fail() {
  printf 'FAIL policy-replay: %s\n' "$1" >&2
  exit 1
}

[ -f "${HOOK_DIR}/l1-policy.py" ] || fail 'live hook missing'
[ -f "${HOOK_DIR}/policy.toon" ] || fail 'live policy missing'
ls -l "${HOOK_DIR}" > "${TMP}/hooks.before" || fail 'hook listing failed'
shasum "${HOOK_DIR}/policy.toon" > "${TMP}/policy.before" || fail 'policy hash failed'

cd "${ROOT_DIR}" || fail 'repo root missing'
python3 "${SCRIPT_DIR}/replay.py" eval \
  --proposal "${SCRIPT_DIR}/proposal.toon" \
  --out "${TMP}/eval" --check || fail 'enforcement replay failed'

grep -Fxq '  adversarial_allowed_proposed: 0' "${TMP}/eval/report.toon" || fail 'adversarial command allowed'
grep -Fxq '  probe_blocked_proposed: 0' "${TMP}/eval/report.toon" || fail 'probe remained blocked'
python3 - "${TMP}/eval/policy.toon.diff" <<'PY' || fail 'policy diff removed an existing rule'
import re
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    for line in stream:
        if line.startswith("-") and not line.startswith("--- "):
            if not re.fullmatch(r"-bash_read_any\[\d+\]\{argv0,note\}:\s*", line):
                sys.exit(1)
PY

cat > "${TMP}/synthetic.jsonl" <<'JSONL'
{"tool":"Bash","decision":"deny","reason_code":"shell_metachar","capability":"","summary":"FOO=1 ps aux","ts":"2026-01-01T00:00:00Z","session_id":"replay"}
{"tool":"Bash","decision":"allow","reason_code":"read_any","capability":"","summary":"ps aux","ts":"2026-01-01T00:00:01Z","session_id":"replay"}
{"tool":"Bash","decision":"ask","reason_code":"requires_approval","capability":"","summary":"BAR=2 python3 -m pytest","ts":"2026-01-01T00:00:02Z","session_id":"replay"}
{"tool":"Read","decision":"allow","reason_code":"non_bash","capability":"","summary":"file","ts":"2026-01-01T00:00:03Z","session_id":"replay"}
{"tool":"Bash","decision":"deny","reason_code":"shell_metachar","capability":"","summary":"ps aux; rm -rf /tmp/x","ts":"2026-01-01T00:00:04Z","session_id":"replay"}
JSONL
python3 "${SCRIPT_DIR}/replay.py" stats --log "${TMP}/synthetic.jsonl" > "${TMP}/stats.toon" || fail 'stats failed'
grep -Fxq '  total: 5' "${TMP}/stats.toon" || fail 'wrong total'
grep -Fxq '  bash: 4' "${TMP}/stats.toon" || fail 'wrong Bash count'
grep -Fxq '  shell_metachar,2' "${TMP}/stats.toon" || fail 'wrong reason count'
grep -Fxq '  read_any,1' "${TMP}/stats.toon" || fail 'wrong read-any count'
grep -Fxq '  requires_approval,1' "${TMP}/stats.toon" || fail 'wrong ask count'
grep -Fxq '  non_bash,1' "${TMP}/stats.toon" || fail 'wrong non-Bash count'
grep -Fxq '  ps,3' "${TMP}/stats.toon" || fail 'wrong argv0 count'
grep -Fxq '  python3,1' "${TMP}/stats.toon" || fail 'wrong assignment parsing'

ls -l "${HOOK_DIR}" > "${TMP}/hooks.after" || fail 'final hook listing failed'
shasum "${HOOK_DIR}/policy.toon" > "${TMP}/policy.after" || fail 'final policy hash failed'
cmp -s "${TMP}/hooks.before" "${TMP}/hooks.after" || fail 'hook listing changed'
cmp -s "${TMP}/policy.before" "${TMP}/policy.after" || fail 'policy content changed'
printf 'PASS policy-replay\n'
