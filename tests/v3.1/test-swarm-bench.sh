#!/bin/bash
set -u

fail() {
  printf 'FAIL test-swarm-bench: %s\n' "$1" >&2
  exit 1
}

tmp=$(mktemp -d "${TMPDIR:-/tmp}/test-swarm-bench.XXXXXX") || fail 'mktemp'
trap 'rm -rf "$tmp"' EXIT
script_dir=$(cd "$(dirname "$0")" && pwd) || fail 'script dir'
bench="${script_dir}/../../bin/swarm-bench"
mkdir -p "$tmp/root" "$tmp/out" || fail 'fixture directories'
cat > "$tmp/token-report" <<'STUB'
#!/bin/sh
[ "$1" = '--since' ] && [ -n "$2" ] && [ "$3" = '--json' ] || exit 3
printf '%s\n' '{"rows":[],"totals":{"input":1,"output":2}}'
STUB
chmod +x "$tmp/token-report" || fail 'stub chmod'
export SWARM_BENCH_SUITES='ok|true
bad|false'
export SWARM_BENCH_ROOT="$tmp/root"
export SWARM_BENCH_OUT="$tmp/out"
export TOKEN_REPORT="$tmp/token-report"

output=$(bash "$bench" 2>&1)
result=$?
[ "$result" -eq 1 ] || fail "expected suite failure exit 1, got $result"
case "$output" in *'suites[2]{name,exit,seconds}:'*'passed: 1'*'failed: 1'*) ;; *) fail 'first run summary' ;; esac
python3 - "$tmp/out" <<'PY' || fail 'first run JSON content'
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

output=$(bash "$bench" --only ok 2>&1)
result=$?
[ "$result" -eq 0 ] || fail "--only ok exit: $result"
case "$output" in *'suites[1]{name,exit,seconds}:'*'passed: 1'*'failed: 0'*) ;; *) fail '--only summary' ;; esac
before=$(python3 -c 'import pathlib,sys; print(len(list(pathlib.Path(sys.argv[1]).glob("*.json"))))' "$tmp/out") || fail 'count before list'
output=$(bash "$bench" --list 2>&1)
result=$?
[ "$result" -eq 0 ] || fail "--list exit: $result"
case "$output" in *'ok|true'*'bad|false'*) ;; *) fail '--list suites' ;; esac
after=$(python3 -c 'import pathlib,sys; print(len(list(pathlib.Path(sys.argv[1]).glob("*.json"))))' "$tmp/out") || fail 'count after list'
[ "$before" -eq "$after" ] || fail '--list wrote JSON'

bash "$bench" --unknown > "$tmp/usage.log" 2>&1
result=$?
[ "$result" -eq 2 ] || fail "unknown option exit: $result"
printf 'PASS test-swarm-bench\n'
