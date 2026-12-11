#!/usr/bin/env bash
# verify-wave: gates with missing prerequisites are SKIPPED; zero executed gates is FAIL; a failing gate is FAIL.
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail() { echo "FAIL test-vacuous-gates: $*"; exit 1; }
mkdir -p "$T/home/.claude/bin"
for f in _swarm-lib.sh _deadline.sh receipt verify-wave; do cp "$ROOT/bin/$f" "$T/home/.claude/bin/" || fail "copy $f"; done
GIT_ID='-c user.name=t -c user.email=t@localhost'
newrepo() { rm -rf "$T/repo"; mkdir "$T/repo"; cd "$T/repo" || exit 1; git init -q; git $GIT_ID commit -q --allow-empty -m i; echo x > f.txt; git add f.txt; git $GIT_ID commit -qm c; }
run() { HOME="$T/home" SWARM_VERIFY_GATE_DEADLINE=60 bash "$T/home/.claude/bin/verify-wave" >"$T/out.txt" 2>&1; echo $?; }

# 1) no gates at all -> never "ALL ... PASSED", exit nonzero, explicit zero-gates message
newrepo; rc=$(run)
[ "$rc" -ne 0 ] || fail "zero-gate repo exited 0"
grep -q "ALL MECHANICAL GATES PASSED" "$T/out.txt" && fail "vacuous run printed ALL MECHANICAL GATES PASSED"
grep -q "ZERO MECHANICAL GATES EXECUTED" "$T/out.txt" || fail "missing zero-gates message"
echo "PASS vacuous repo: rc=$rc"

# 2) one passing test gate, tsc+lint skipped -> not 'ALL', reports 1 executed 2 skipped
newrepo; printf '{"scripts":{"test":"exit 0"}}' > package.json; git add package.json; git $GIT_ID commit -qm p
rc=$(run)
grep -q "ALL MECHANICAL GATES PASSED" "$T/out.txt" && fail "partial run printed ALL ..."
grep -q "1 executed, 2 skipped" "$T/out.txt" || fail "missing '1 executed, 2 skipped' (got: $(grep MECHANICAL "$T/out.txt" | head -2))"
grep -q "ZERO MECHANICAL GATES" "$T/out.txt" && fail "partial run misreported as zero gates"
echo "PASS partial repo"

# 3) failing gate stays FAIL
newrepo; printf '{"scripts":{"test":"exit 1"}}' > package.json; git add package.json; git $GIT_ID commit -qm p
rc=$(run); [ "$rc" -ne 0 ] || fail "failing gate exited 0"
echo "PASS failing gate: rc=$rc"
echo "PASS test-vacuous-gates"
