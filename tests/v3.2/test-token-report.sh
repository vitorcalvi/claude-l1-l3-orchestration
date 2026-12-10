#!/usr/bin/env bash
# v3.2 token-report tests: path assumptions, crash safety, invalid input handling
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/token-report-v3.2.XXXXXX")"

fail() { echo "FAIL: $1" >&2; exit 1; }

# Save original HOME
ORIG_HOME="${HOME:-}"

cleanup() {
  rc=$?
  if [ "$rc" -eq 0 ]; then echo "PASS token-report-v3.2"; else echo "FAIL token-report-v3.2" >&2; fi
  rm -rf "$tmp"
}
trap cleanup EXIT

# --- Test 1: Basic operation with HOME not set and no --root (should fail gracefully) ---
set +e
HOME="" python3 "$repo_root/bin/token-report" --json > "$tmp/out.json" 2>&1; RC=$?
set -e
[ "$RC" -eq 2 ] || fail "should exit 2 when HOME not set and no --root: $(cat "$tmp/out.json")"
grep -q "HOME not set and no --root" "$tmp/out.json" || fail "should report HOME not set and no --root: $(cat "$tmp/out.json")"

# --- Test 1b: Basic operation with HOME not set but --root provided (should succeed) ---
mkdir -p "$tmp/empty-project"
set +e
HOME="" python3 "$repo_root/bin/token-report" --root "$tmp/empty-project" --json > "$tmp/out2.json" 2>&1; RC=$?
set -e
[ "$RC" -eq 0 ] || fail "should exit 0 when HOME not set but --root provided: $(cat "$tmp/out2.json")"

# --- Test 2: Normal operation with valid data ---
mkdir -p "$tmp/project-one/sess-001/subagents"
cat > "$tmp/project-one/sess-001.jsonl" <<'JSONL'
{"type":"assistant","timestamp":"2026-01-01T00:00:00Z","sessionId":"sess-001","requestId":"req-1","message":{"id":"msg-1","model":"claude-sonnet-4-5","usage":{"input_tokens":10,"output_tokens":4,"cache_read_input_tokens":20,"cache_creation_input_tokens":3}}}
{"type":"assistant","timestamp":"2026-01-01T00:00:00Z","sessionId":"sess-001","requestId":"req-1","message":{"id":"msg-1","model":"claude-sonnet-4-5","usage":{"input_tokens":10,"output_tokens":4,"cache_read_input_tokens":20,"cache_creation_input_tokens":3}}}
{"type":"user","timestamp":"2026-01-01T00:00:01Z","message":{"content":"ignored"}}
{"type":"assistant","timestamp":"2026-01-01T00:00:02Z","sessionId":"sess-001","requestId":"req-2","message":{"id":"msg-2","model":"claude-sonnet-4-5","usage":{"input_tokens":5,"output_tokens":6,"cache_read_input_tokens":7,"cache_creation_input_tokens":2}}}
{bad-json
JSONL
cat > "$tmp/project-one/sess-001/subagents/agent-42.jsonl" <<'JSONL'
{"type":"assistant","timestamp":"2026-01-01T00:00:03Z","sessionId":"sess-001","requestId":"req-3","message":{"id":"msg-3","model":"claude-haiku-5-5","usage":{"input_tokens":2,"output_tokens":3,"cache_read_input_tokens":5,"cache_creation_input_tokens":1}}}
JSONL

python3 "$repo_root/bin/token-report" --root "$tmp" --json > "$tmp/report.json"
python3 "$repo_root/bin/token-report" --root "$tmp" --by model --json > "$tmp/models.json"
python3 "$repo_root/bin/token-report" --root "$tmp" > "$tmp/report.toon"

python3 - "$tmp/report.json" "$tmp/models.json" "$tmp/report.toon" <<'PY'
import json
import pathlib
import sys

session = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
models = json.loads(pathlib.Path(sys.argv[2]).read_text(encoding="utf-8"))
toon = pathlib.Path(sys.argv[3]).read_text(encoding="utf-8")
assert session["skipped_lines"] == 1, session
assert session["totals"] == {
    "sessions": 1, "subagents": 1, "first_turn_ctx": 33,
    "input": 17, "output": 13, "cache_read": 32, "cache_create": 6,
}, session["totals"]
assert session["rows"] == [{
    "session": "sess-001", "project": "project-one", "first_turn_ctx": 33,
    "input": 17, "output": 13, "cache_read": 32, "cache_create": 6,
    "models": ["claude-haiku-5-5", "claude-sonnet-4-5"], "subagents": 1,
}], session["rows"]
assert len(models["rows"]) == 2, models
assert {row["model"] for row in models["rows"]} == {
    "claude-haiku-5-5", "claude-sonnet-4-5"
}, models
assert models["totals"] == session["totals"]
assert toon.startswith("sessions[1]"), toon
PY

# --- Test 3: Invalid --since argument ---
status=0
python3 "$repo_root/bin/token-report" --root "$tmp" --since not-a-date > /dev/null 2>&1 || status=$?
[ "$status" -eq 2 ] || fail "should exit 2 for invalid --since"

# --- Test 4: Prohibited directory check ---
mkdir -p "$tmp/.ssh"
RC=0
HOME="$tmp" python3 "$repo_root/bin/token-report" --root "$tmp/.ssh" > /dev/null 2>&1 || RC=$?
[ "$RC" -eq 2 ] || fail "should exit 2 for prohibited directory"

# --- Test 5: Corrupted JSONL file (should skip bad lines) ---
mkdir -p "$tmp/project-two/sess-002"
cat > "$tmp/project-two/sess-002.jsonl" <<'JSONL'
{"type":"assistant","timestamp":"2026-01-01T00:00:00Z","sessionId":"sess-002","requestId":"req-1","message":{"id":"msg-1","model":"claude-sonnet-4-5","usage":{"input_tokens":10,"output_tokens":4}}}
{completely invalid
{"type":"assistant","timestamp":"2026-01-01T00:00:00Z","sessionId":"sess-002","requestId":"req-2","message":{"id":"msg-2","model":"claude-sonnet-4-5","usage":{"input_tokens":5,"output_tokens":6}}}
JSONL

python3 "$repo_root/bin/token-report" --root "$tmp" --json > "$tmp/report2.json"
python3 - "$tmp/report2.json" <<'PY'
import json, pathlib, sys
session = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
assert session["skipped_lines"] >= 1, "should skip invalid lines"
assert session["totals"]["sessions"] >= 2, "should have at least 2 projects"
PY

# --- Test 6: Empty root directory ---
mkdir -p "$tmp/empty-project"
python3 "$repo_root/bin/token-report" --root "$tmp/empty-project" --json > "$tmp/empty.json"
python3 - "$tmp/empty.json" <<'PY'
import json, pathlib, sys
session = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
assert session["totals"]["sessions"] == 0
assert session["rows"] == []
PY

echo "PASS token-report-v3.2: basic, invalid since, prohibited dir, corrupted jsonl, empty dir, no HOME"