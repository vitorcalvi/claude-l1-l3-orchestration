#!/usr/bin/env bash
# lab-ask end to end against a mock MCP server: direct runs get an automatic send journal (a retry after a send is refused,
# LAB_RESEND=1 overrides), a completed reply clears it, the tab is kept open when the prompt was sent without a complete
# reply, and every process uses its own JS global names.
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
[ -f "$ROOT/bin/lab-ask" ] || { echo "NOT_APPLICABLE test-lab-ask-journal-keep: bin/lab-ask not in this checkout"; exit 0; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/home"
cat > "$T/providers.toon" <<'E'
providers[1]{name,origin,tab_hint,allow_code,composer,send,stop,reply}:
  "testprov","https://ok.local","","true","#c","#s","#stop","#r"
E
cat > "$T/mock.py" <<'PY'
import json, os, sys
LOG = os.environ["LAB_MOCK_LOG"]
HANG = os.environ.get("LAB_MOCK_MODE") == "hang"
def reply(mid, value):
    body = json.dumps({"ok": True, "value": value})
    sys.stdout.write(json.dumps({"jsonrpc": "2.0", "id": mid, "result": {"content": [{"type": "text", "text": body}]}}) + "\n")
    sys.stdout.flush()
for line in sys.stdin:
    if not line.strip():
        continue
    msg = json.loads(line)
    if "id" not in msg:
        continue
    mid, method = msg["id"], msg.get("method")
    if method != "tools/call":
        sys.stdout.write(json.dumps({"jsonrpc": "2.0", "id": mid, "result": {"capabilities": {}}}) + "\n"); sys.stdout.flush()
        continue
    code = msg["params"].get("arguments", {}).get("code", "")
    open(LOG, "a").write(code + "\n---\n")
    if "LAB_SEND" in code:
        reply(mid, json.dumps({"ok": True}))
    elif "LAB_VERIFY_SEND" in code:
        reply(mid, json.dumps({"advanced": True}))
    elif "LAB_POLL" in code:
        val = {"hasStop": True, "count": 1, "text": ""} if HANG else {"hasStop": False, "count": 1, "text": "MOCK REPLY OK long enough text that satisfies length requirements"}
        reply(mid, json.dumps(val))
    elif "LAB_MEDIA" in code:
        reply(mid, json.dumps([]))
    elif "LAB_FILL" in code:
        reply(mid, json.dumps({"ok": True, "baselineCount": 0, "baselineText": ""}))
    elif "tabs.new" in code:
        reply(mid, json.dumps({"created": True, "id": "mock-tab", "url": "https://ok.local/"}))
    else:
        reply(mid, json.dumps(True))
PY
J="$T/journal"
lab() {  # lab MODE OUTNAME [EXTRA_ENV...] [-- prompt]; prints the exit code
  local mode="$1" outn="$2" tmo=20; shift 2
  [ "$mode" = hang ] && tmo=3  # a complete reply needs >= 2 stable polls (3s apart)
  env HOME="$T/home" LAB_JOURNAL_DIR="$J" LAB_PROVIDERS="$T/providers.toon" LAB_ASK_MCP_CMD="python3 -I $T/mock.py" \
      LAB_MOCK_LOG="$T/mock.log" LAB_MOCK_MODE="$mode" "$@" \
      python3 -I "$ROOT/bin/lab-ask" --timeout "$tmo" --provider testprov --new-tab --out "$T/$outn" "hello world prompt here" >"$T/stdout" 2>"$T/stderr"
  echo $?
}
sends() { grep -c 'LAB_SEND' "$T/mock.log" 2>/dev/null || true; }
keep_is() { grep -q "const keep = $1;" "$T/mock.log"; }
fail() { echo "FAIL test-lab-ask-journal-keep: $*"; sed 's/^/  stderr: /' "$T/stderr" | tail -5; exit 1; }

# A: sent, never completes -> timeout (3); tab kept; identical retry refused (8) without a second send; LAB_RESEND=1 sends again
: > "$T/mock.log"
[ "$(lab hang a)" = 3 ] || fail "A1 expected exit 3"
[ "$(find "$J" -type f | wc -l | tr -d ' ')" = 1 ] || fail "A1 journal not left behind"
[ "$(sends)" = 1 ] || fail "A1 expected 1 send"
keep_is true || fail "A1 tab must be kept (keep = true)"
[ "$(lab hang a)" = 8 ] || fail "A2 expected exit 8 on retry"
[ "$(sends)" = 1 ] || fail "A2 retry must not send"
[ "$(lab hang b)" = 3 ] || fail "A2b a different --out is a different job"
[ "$(sends)" = 2 ] || fail "A2b expected the second job to send"
[ "$(lab hang a LAB_RESEND=1)" = 3 ] || fail "A3 expected exit 3 with LAB_RESEND=1"
[ "$(sends)" = 3 ] || fail "A3 LAB_RESEND=1 must send again"

# A4: LAB_CLOSE_ON_FAIL=1 closes the tab even after a send
rm -rf "$J"; : > "$T/mock.log"
[ "$(lab hang c LAB_CLOSE_ON_FAIL=1)" = 3 ] || fail "A4 expected exit 3"
keep_is false || fail "A4 LAB_CLOSE_ON_FAIL=1 must give keep = false"

# A5: a journal older than the max age no longer blocks
rm -rf "$J"; : > "$T/mock.log"
[ "$(lab hang d)" = 3 ] || fail "A5 setup"
[ "$(lab hang d LAB_AUTO_JOURNAL_MAX_AGE=0)" = 3 ] || fail "A5 expired journal must allow the send"
[ "$(sends)" = 2 ] || fail "A5 expected 2 sends"

# B: complete reply -> exit 0, journal cleared, tab closed, identical re-run sends again
rm -rf "$J"; : > "$T/mock.log"
[ "$(lab ok e)" = 0 ] || fail "B1 expected exit 0"
[ -z "$(ls -A "$J" 2>/dev/null)" ] || fail "B1 journal must be cleared after a complete reply"
keep_is false || fail "B1 keep = false expected"
[ "$(lab ok e)" = 0 ] || fail "B2 re-run expected exit 0"
[ "$(sends)" = 2 ] || fail "B2 re-run must send again"

# C: LAB_JOB_ID (lab-fan) keeps its reply_complete record and is still refused on reuse
rm -rf "$J"; : > "$T/mock.log"
[ "$(lab ok f LAB_JOB_ID=fanjob1)" = 0 ] || fail "C1 expected exit 0"
grep -q reply_complete "$J/fanjob1.json" || fail "C1 reply_complete record expected"
[ "$(lab ok f LAB_JOB_ID=fanjob1)" = 8 ] || fail "C2 reused LAB_JOB_ID must be refused"

# D: blocked before any send (secret-shaped prompt, built at runtime) leaves no journal and sends nothing
rm -rf "$J"; : > "$T/mock.log"
S="AKIA""ABCDEFGHIJKLMNOP"
env HOME="$T/home" LAB_JOURNAL_DIR="$J" LAB_PROVIDERS="$T/providers.toon" LAB_ASK_MCP_CMD="python3 -I $T/mock.py" LAB_MOCK_LOG="$T/mock.log" \
  python3 -I "$ROOT/bin/lab-ask" --timeout 3 --provider testprov --new-tab --out "$T/g" "my token is $S" >/dev/null 2>"$T/stderr"; rc=$?
[ "$rc" != 0 ] || fail "D expected a refusal"
[ "$(sends)" = 0 ] || fail "D must not send"
[ -z "$(ls -A "$J" 2>/dev/null)" ] || fail "D must leave no journal"

# E: each process names its JS globals differently
rm -rf "$J"; : > "$T/mock.log"
lab ok h >/dev/null; lab ok i >/dev/null
n=$(grep -o '__labAskTab_[a-f0-9]\{12\}' "$T/mock.log" | sort -u | wc -l | tr -d ' ')
[ "$n" = 2 ] || fail "E expected 2 distinct tab variable names, got $n"
grep -q '__labAskTab[^_]' "$T/mock.log" && fail "E unsuffixed global name leaked"

echo "PASS test-lab-ask-journal-keep"
