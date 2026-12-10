#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RECEIPT="${SCRIPT_DIR}/../../bin/receipt"
VERIFY_WAVE="${SCRIPT_DIR}/../../bin/verify-wave"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/receipt-test.XXXXXX")"
DONE=0
cleanup() {
  rc=$?
  if [ "$DONE" -eq 0 ]; then printf 'FAIL test-receipt: unexpected exit %s\n' "$rc"; fi
  rm -rf "$TMP"
}
trap cleanup EXIT
fail() { printf 'FAIL test-receipt: %s\n' "$1"; DONE=1; exit 1; }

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
INDEX_BEFORE="$(git -C "$REPO" diff --cached --stat)"

expect_ok() {
  "$RECEIPT" check --repo "$REPO" --store "$STORE" > "$TMP/result" 2>&1 || fail "check should succeed: $(cat "$TMP/result")"
  grep -Eq '^OK pass0 [[:xdigit:]]{40}$' "$TMP/result" || fail "unexpected OK output: $(cat "$TMP/result")"
}
expect_error() {
  expected="$1"
  rc=0
  "$RECEIPT" check --repo "$REPO" --store "$STORE" > "$TMP/result" 2>&1 || rc=$?
  [ "$rc" -eq 1 ] || fail "expected exit 1 for $expected, got $rc"
  grep -q "^${expected}" "$TMP/result" || fail "expected $expected, got $(cat "$TMP/result")"
}

"$RECEIPT" write --repo "$REPO" --status PASS --exit 0 --job pass0 --logs "$LOGS" --store "$STORE" > /dev/null || fail 'write PASS'
expect_ok
printf 'changed\n' > "$REPO/tracked.txt"
expect_error TREE_MISMATCH
git -C "$REPO" checkout -- tracked.txt
expect_ok
printf 'untracked\n' > "$REPO/new.txt"
expect_error TREE_MISMATCH
rm "$REPO/new.txt"
expect_ok
printf 'tampered\n' > "$LOGS/a.log"
expect_error LOG_TAMPERED
printf 'log original\n' > "$LOGS/a.log"
expect_ok
"$RECEIPT" write --repo "$REPO" --status FAIL --exit 1 --job fail1 --logs "$LOGS" --store "$STORE" > /dev/null || fail 'write FAIL'
expect_error FAILED

REPO_KEY="$(python3 -c 'import hashlib, os, sys; p = os.path.realpath(sys.argv[1]); print(os.path.basename(p) + "-" + hashlib.sha256(p.encode()).hexdigest()[:8])' "$REPO")"
RECEIPT_DIR="$STORE/$REPO_KEY"
python3 - "$RECEIPT_DIR" <<'PY'
import json
from pathlib import Path
import sys
folder = Path(sys.argv[1])
source = sorted(folder.glob('*.json'))[-1]
record = json.loads(source.read_text(encoding='utf-8'))
record['status'] = 'VERIFIED'
record['tree_hash'] = '0' * 40
record['finished_at'] = '9999-12-31T23:59:59.999999Z'
(folder / '99991231T235959999999Z-forged.json').write_text(json.dumps(record), encoding='utf-8')
PY
expect_error TREE_MISMATCH
INDEX_AFTER="$(git -C "$REPO" diff --cached --stat)"
[ "$INDEX_BEFORE" = "$INDEX_AFTER" ] || fail 'real git index changed'
bash -n "$VERIFY_WAVE" || fail 'verify-wave bash syntax'
COUNT="$(grep -c 'receipt" write' "$VERIFY_WAVE" || true)"
[ "$COUNT" = "1" ] || fail "verify-wave hook count $COUNT (expected 1)"
DONE=1
printf 'PASS test-receipt: content, logs, failures, forgery, index and hook\n'
