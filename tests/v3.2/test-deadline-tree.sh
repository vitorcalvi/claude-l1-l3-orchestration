#!/usr/bin/env bash
# with_deadline must kill the whole process tree, return 124, free downstream pipes, and pass through rc.
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=/dev/null
. "$ROOT/bin/_deadline.sh"
fail() { echo "FAIL test-deadline-tree: $*"; exit 1; }
G=$((60 + $$ % 30)).$((RANDOM % 900 + 100))   # unique fractional sleep duration used as marker
start=$SECONDS
with_deadline 1 bash -c "sleep $G & sleep $G; wait" >/dev/null 2>&1; rc=$?
el=$((SECONDS - start))
[ "$rc" -eq 124 ] || fail "rc=$rc want 124"
[ "$el" -le 5 ] || fail "took ${el}s for a 1s deadline"
sleep 0.5
if ps -axo command | grep -F "sleep $G" | grep -v grep >/dev/null; then pkill -f "sleep $G"; fail "orphan grandchild survived"; fi
echo "PASS tree killed: rc=$rc elapsed=${el}s"

# 2) pipeline must reach EOF promptly (grandchild holds the pipe)
start=$SECONDS
with_deadline 1 bash -c "sleep $G & sleep $G; wait" 2>&1 | cat >/dev/null
el=$((SECONDS - start))
[ "$el" -le 5 ] || { pkill -f "sleep $G"; fail "pipeline held open ${el}s"; }
echo "PASS pipeline closed: elapsed=${el}s"

# 3) rc pass-through and fast path
with_deadline 5 bash -c 'exit 7'; [ $? -eq 7 ] || fail "rc pass-through"
with_deadline 5 true || fail "true failed"
echo "PASS test-deadline-tree"
