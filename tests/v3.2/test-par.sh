#!/usr/bin/env bash
# par: invalid -j is rejected (no silent unlimited concurrency); results and exit codes are correct.
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
[ -f "$ROOT/bin/par" ] || { echo "NOT_APPLICABLE test-par"; exit 0; }
fail() { echo "FAIL test-par: $*"; exit 1; }
bash "$ROOT/bin/par" -j abc 'true' >/dev/null 2>&1; [ $? -eq 2 ] || fail "-j abc accepted"
bash "$ROOT/bin/par" -j -1 'true' >/dev/null 2>&1; [ $? -eq 2 ] || fail "-j -1 accepted"
out=$(bash "$ROOT/bin/par" -j 2 'echo a' 'echo b' 'echo c' 2>&1); rc=$?
[ "$rc" -eq 0 ] || fail "good run rc=$rc"
for x in a b c; do grep -q "^$x\$" <<<"$out" || fail "missing output $x"; done
bash "$ROOT/bin/par" 'true' 'exit 3' >/dev/null 2>&1; [ $? -eq 1 ] || fail "failing command not reported"
M="$((60 + $$ % 30)).$((RANDOM % 900 + 100))"
bash "$ROOT/bin/par" "sleep $M" "sleep $M" >/dev/null 2>&1 &
P=$!; sleep 1; kill -TERM "$P"; wait "$P" 2>/dev/null; sleep 1
if ps -axo command | grep -F "sleep $M" | grep -v grep >/dev/null; then pkill -f "sleep $M"; fail "workers survived TERM to par"; fi
echo "PASS test-par"
