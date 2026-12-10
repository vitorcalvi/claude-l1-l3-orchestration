#!/usr/bin/env bash
# Regression: gates and coding engines must be bounded by a deadline (no unbounded waits, no false PASS).
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail() { echo "FAIL test-deadlines: $*"; exit 1; }

# 1) verify-wave: a hanging local gate must time out and the run must NOT pass.
mkdir -p "$T/home/.claude/bin"
for f in _swarm-lib.sh _deadline.sh receipt verify-wave; do cp "$ROOT/bin/$f" "$T/home/.claude/bin/" || fail "copy $f"; done
R="$T/repo"; mkdir "$R"; cd "$R" || fail cd
git init -q; git -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m i
printf '{"scripts":{"test":"sleep 60"}}' > package.json; git add package.json
git -c user.name=t -c user.email=t@example.test commit -qm p
start=$SECONDS
HOME="$T/home" SWARM_VERIFY_GATE_DEADLINE=2 bash "$T/home/.claude/bin/verify-wave" >"$T/vw.out" 2>&1; rc=$?
el=$((SECONDS - start))
[ "$rc" -ne 0 ] || fail "verify-wave exited 0 with a hung gate (false PASS)"
[ "$el" -lt 40 ] || fail "verify-wave took ${el}s despite 2s gate deadline"
echo "PASS verify-wave bounded: rc=$rc elapsed=${el}s"

# 2) code-lane: hung engines must be killed and the lane must report all-engines-failed (exit 9).
mkdir -p "$T/bin" "$T/work"
for e in codex agy; do printf '#!/bin/bash\nsleep 60\n' > "$T/bin/$e"; chmod +x "$T/bin/$e"; done
start=$SECONDS
PATH="$T/bin:$PATH" CODE_LANE_TIMEOUT=2 CODE_LANE_HEALTH="$T/health.json" \
  bash "$ROOT/bin/code-lane" -C "$T/work" -o "$T/out.md" "noop" >"$T/cl.out" 2>&1; rc=$?
el=$((SECONDS - start))
[ "$rc" -eq 9 ] || fail "code-lane rc=$rc (want 9) after hung engines"
[ "$el" -lt 30 ] || fail "code-lane took ${el}s despite 2s deadline"
echo "PASS code-lane bounded: rc=$rc elapsed=${el}s"
echo "PASS test-deadlines"
