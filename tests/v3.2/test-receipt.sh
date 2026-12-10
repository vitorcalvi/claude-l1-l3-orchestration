#!/usr/bin/env bash
# v3.2 receipt tests: crash/partial-write safety, invalid receipt handling, truncated file
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RECEIPT="${SCRIPT_DIR}/../../bin/receipt"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/receipt-test-v3.2.XXXXXX")"
DONE=0
cleanup() {
  rc=$?
  if [ "$DONE" -eq 0 ]; then printf 'FAIL test-receipt-v3.2: unexpected exit %s\n' "$rc"; fi
  rm -rf "$TMP"
}
trap cleanup EXIT
fail() { printf 'FAIL test-receipt-v3.2: %s\n' "$1"; DONE=1; exit 1; }

REPO="$TMP/repo"
STORE="$TMP/store"
LOGS="$REPO/.integration/logs"
mkdir -p "$LOGS" "$STORE"
git init -q "$REPO"
git -C "$REPO" config user.name 'Receipt Test'
git -C "$REPO" config user.email 'receipt-test@localhost'
printf 'original\n' > "$REPO/tracked.txt"
git -C "$REPO" add tracked.txt
git -C "$REPO" -c core.hooksPath=/dev/null commit -qm initial
printf 'log original\n' > "$LOGS/a.log"

expect_ok() {
  "$RECEIPT" check --repo "$REPO" --store "$STORE" > "$TMP/result" 2>&1 || fail "check should succeed: $(cat "$TMP/result")"
  grep -Eq '^OK pass0 [[:xdigit:]]{40}$' "$TMP/result" || fail "unexpected OK output: $(cat "$TMP/result")"
}

# --- Basic write/read ---
"$RECEIPT" write --repo "$REPO" --status PASS --exit 0 --job pass0 --logs "$LOGS" --store "$STORE" > /dev/null || fail 'write PASS'
expect_ok

# --- Truncated file (simulate partial write crash) ---
REPO_KEY="$(python3 -c 'import hashlib, os, sys; p = os.path.realpath(sys.argv[1]); print(os.path.basename(p) + "-" + hashlib.sha256(p.encode()).hexdigest()[:8])' "$REPO")"
RECEIPT_DIR="$STORE/$REPO_KEY"
python3 - "$RECEIPT_DIR" <<'PY'
import json
from pathlib import Path
import sys
folder = Path(sys.argv[1])
source = sorted(folder.glob('*.json'))[-1]
record = json.loads(source.read_text(encoding='utf-8'))
# Write truncated JSON (partial write) with FUTURE timestamp to make it "newest"
truncated = json.dumps(record)[:50]  # intentionally incomplete
(folder / '99991231T235959999999Z-truncated.json').write_text(truncated, encoding='utf-8')
PY
# check should STILL PASS because it skips the invalid truncated file and finds the valid one
expect_ok

# --- Invalid JSON receipt (also with future timestamp) ---
python3 - "$RECEIPT_DIR" <<'PY'
from pathlib import Path
import sys
folder = Path(sys.argv[1])
(folder / '99991231T235959999998Z-invalid.json').write_text('{not valid json}', encoding='utf-8')
PY
# check should STILL PASS because it skips invalid receipts
expect_ok

# --- Valid receipt but wrong schema (older timestamp so not "newest") ---
python3 - "$RECEIPT_DIR" <<'PY'
import json
from pathlib import Path
import sys
folder = Path(sys.argv[1])
source = sorted(folder.glob('*.json'))[0]
record = json.loads(source.read_text(encoding='utf-8'))
record['schema'] = 'receipt/v1'
(folder / '20250101T000002000000Z-wrong-schema.json').write_text(json.dumps(record), encoding='utf-8')
PY
# check should still pass (uses newest valid receipt)
expect_ok

# --- Valid receipt but wrong repo (older timestamp) ---
python3 - "$RECEIPT_DIR" <<'PY'
import json
from pathlib import Path
import sys
folder = Path(sys.argv[1])
source = sorted(folder.glob('*.json'))[0]
record = json.loads(source.read_text(encoding='utf-8'))
record['repo'] = '/nonexistent/repo'
(folder / '20250101T000003000000Z-wrong-repo.json').write_text(json.dumps(record), encoding='utf-8')
PY
expect_ok

# --- Valid receipt but wrong status (older timestamp) ---
python3 - "$RECEIPT_DIR" <<'PY'
import json
from pathlib import Path
import sys
folder = Path(sys.argv[1])
source = sorted(folder.glob('*.json'))[0]
record = json.loads(source.read_text(encoding='utf-8'))
record['status'] = 'FAILED'
(folder / '20250101T000004000000Z-wrong-status.json').write_text(json.dumps(record), encoding='utf-8')
PY
expect_ok

# --- last command handles invalid receipts gracefully (no crash) ---
"$RECEIPT" last --repo "$REPO" --store "$STORE" > "$TMP/last.out" 2>&1 || fail "last should not crash on invalid receipts"
grep -q "receipts\[" "$TMP/last.out" || fail "last output missing receipts header: $(cat "$TMP/last.out")"

# --- show command handles invalid receipts gracefully ---
set +e
"$RECEIPT" show "$RECEIPT_DIR/99991231T235959999999Z-truncated.json" > "$TMP/show.out" 2>&1
rc=$?
set -e
[ "$rc" -eq 1 ] || fail "show should exit 1 for truncated receipt"
grep -q "invalid_receipt" "$TMP/show.out" || fail "show should report invalid_receipt: $(cat "$TMP/show.out")"

set +e
"$RECEIPT" show "$RECEIPT_DIR/99991231T235959999998Z-invalid.json" > "$TMP/show.out" 2>&1
rc=$?
set -e
[ "$rc" -eq 1 ] || fail "show should exit 1 for invalid JSON receipt"
grep -q "invalid_receipt" "$TMP/show.out" || fail "show should report invalid_receipt: $(cat "$TMP/show.out")"

set +e
"$RECEIPT" show "$RECEIPT_DIR/20250101T000002000000Z-wrong-schema.json" > "$TMP/show.out" 2>&1
rc=$?
set -e
[ "$rc" -eq 0 ] || fail "show should exit 0 for valid JSON even if wrong schema"

# --- Atomic write test: simulate crash during write ---
# We can't easily simulate a crash, but we can verify the temp file pattern
# by checking no .tmp files remain after successful write
"$RECEIPT" write --repo "$REPO" --status PASS --exit 0 --job pass2 --logs "$LOGS" --store "$STORE" > /dev/null || fail 'write PASS2'
find "$RECEIPT_DIR" -name "*.tmp" | grep -q . && fail "temp file left behind after write" || true

DONE=1
printf 'PASS test-receipt-v3.2: basic, truncated, invalid JSON, wrong schema/repo/status, last/show error handling, atomic write\n'