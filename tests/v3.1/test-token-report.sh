#!/bin/bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/token-report.XXXXXX")"
cleanup() {
  local rc=$?
  if [ "$rc" -eq 0 ]; then
    echo "PASS token-report"
  else
    echo "FAIL token-report" >&2
  fi
  rm -rf "$tmp"
  exit "$rc"
}
trap cleanup EXIT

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

status=0
python3 "$repo_root/bin/token-report" --root "$tmp" --since not-a-date > /dev/null 2>&1 || status=$?
[ "$status" -eq 2 ]
