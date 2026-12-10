#!/usr/bin/env bash
# lab-fan must refuse duplicate providers in --each (would submit the same prompt twice) before launching anything.
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
[ -f "$ROOT/bin/lab-fan" ] || { echo "NOT_APPLICABLE test-lab-fan-guards"; exit 0; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
printf 'x' > "$T/b.md"
out=$(python3 -I "$ROOT/bin/lab-fan" -o "$T/o" --each chatgpt,chatgpt "$T/b.md" 2>&1); rc=$?
[ "$rc" -ne 0 ] || { echo "FAIL test-lab-fan-guards: duplicate providers accepted"; exit 1; }
grep -q "duplicate provider" <<<"$out" || { echo "FAIL test-lab-fan-guards: wrong message: $out"; exit 1; }
[ ! -e "$T/o/status.jsonl" ] || { echo "FAIL test-lab-fan-guards: jobs were launched"; exit 1; }
echo "PASS test-lab-fan-guards"
