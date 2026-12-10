#!/usr/bin/env bash
# lab-fan re-run into an existing out dir must not truncate an existing non-empty reply.
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
[ -f "$ROOT/bin/lab-fan" ] || { echo "NOT_APPLICABLE test-lab-fan-rerun"; exit 0; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
printf '#!/bin/bash\nexit 8\n' > "$T/fake-ask"; chmod +x "$T/fake-ask"
printf 'x' > "$T/job.md"; mkdir -p "$T/o"; printf 'KEEP-ME' > "$T/o/01-chatgpt-job.md"
LAB_FAN_ASK="$T/fake-ask" python3 -I "$ROOT/bin/lab-fan" -o "$T/o" --spread chatgpt "$T/job.md" >/dev/null 2>&1
[ "$(cat "$T/o/01-chatgpt-job.md")" = "KEEP-ME" ] || { echo "FAIL test-lab-fan-rerun: existing reply was clobbered"; exit 1; }
[ -f "$T/o/01-chatgpt-job.rerun.md" ] || { echo "FAIL test-lab-fan-rerun: rerun output not redirected"; exit 1; }
echo "PASS test-lab-fan-rerun"
