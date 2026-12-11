#!/bin/bash
# test-swarm-bench-fail.sh: proves swarm-bench returns nonzero when a suite fails
# Offline, temp dir, no live calls.
set -u

fail() {
  printf 'FAIL test-swarm-bench-fail: %s\n' "$1" >&2
  exit 1
}

tmp=$(mktemp -d "${TMPDIR:-/tmp}/test-swarm-bench-fail.XXXXXX") || fail 'mktemp'
trap 'rm -rf "$tmp"' EXIT
script_dir=$(cd "$(dirname "$0")" && pwd) || fail 'script dir'
bench="${script_dir}/../../bin/swarm-bench"
mkdir -p "$tmp/root" "$tmp/out" || fail 'fixture directories'

# Token report stub that outputs valid JSON
cat > "$tmp/token-report" <<'STUB'
#!/bin/sh
[ "$1" = '--since' ] && [ -n "$2" ] && [ "$3" = '--json' ] || exit 3
printf '%s\n' '{"rows":[],"totals":{"input":1,"output":2}}'
STUB
chmod +x "$tmp/token-report" || fail 'stub chmod'

# Define two suites: one passes (true), one fails (false)
export SWARM_BENCH_SUITES='ok|true
bad|false'
export SWARM_BENCH_ROOT="$tmp/root"
export SWARM_BENCH_OUT="$tmp/out"
export TOKEN_REPORT="$tmp/token-report"

# Run swarm-bench - it should fail because 'bad' suite returns non-zero
output=$(bash "$bench" 2>&1)
result=$?

# The key assertion: swarm-bench must return non-zero when any suite fails
[ "$result" -ne 0 ] || fail "expected non-zero exit when suite fails, got 0"

# Verify the output shows the failure
case "$output" in
  *'failed: 1'*) ;;
  *) fail "output missing 'failed: 1': $output" ;;
esac

# Verify JSON output also reflects the failure
python3 - "$tmp/out" <<'PY' || fail 'JSON content verification'
import json
import pathlib
import sys

files = list(pathlib.Path(sys.argv[1]).glob('*.json'))
if len(files) != 1:
    sys.exit(1)
data = json.loads(files[0].read_text(encoding='utf-8'))
if (data.get('schema') != 'swarm-bench/v1' or
        data.get('passed') != 1 or data.get('failed') != 1 or
        data.get('claude_tokens', {}).get('output') != 2 or
        [(suite['name'], suite['exit']) for suite in data['suites']] !=
        [('ok', 0), ('bad', 1)]):
    sys.exit(1)
PY

printf 'PASS test-swarm-bench-fail\n'