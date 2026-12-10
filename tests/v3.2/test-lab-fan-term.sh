#!/usr/bin/env bash
# lab-fan: SIGTERM must terminate its running lab-ask children (no orphans).
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
[ -f "$ROOT/bin/lab-fan" ] || { echo "NOT_APPLICABLE test-lab-fan-term"; exit 0; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
M="$((600 + $$ % 300)).$((RANDOM % 900 + 100))"
printf '#!/bin/bash\nexec sleep %s\n' "$M" > "$T/fake-ask"; chmod +x "$T/fake-ask"
printf 'x' > "$T/job.md"
LAB_FAN_ASK="$T/fake-ask" python3 -I "$ROOT/bin/lab-fan" -o "$T/o" --spread chatgpt --timeout 900 "$T/job.md" >/dev/null 2>&1 &
P=$!
for _ in $(seq 1 30); do ps -axo command | grep -F "sleep $M" | grep -v grep >/dev/null && break; sleep 0.5; done
ps -axo command | grep -F "sleep $M" | grep -v grep >/dev/null || { kill "$P" 2>/dev/null; echo "FAIL test-lab-fan-term: child never started"; exit 1; }
kill -TERM "$P"; wait "$P" 2>/dev/null; sleep 1
if ps -axo command | grep -F "sleep $M" | grep -v grep >/dev/null; then pkill -f "sleep $M"; echo "FAIL test-lab-fan-term: orphan survived SIGTERM"; exit 1; fi
echo "PASS test-lab-fan-term"
