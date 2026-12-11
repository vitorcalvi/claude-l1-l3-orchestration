#!/bin/bash
# run-offline.sh: executes all offline tests and reports PASS/FAIL with exit codes.
# Skips live/builder tests (smoke-e2e.sh) with NOT_APPLICABLE.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

PASS_COUNT=0
FAIL_COUNT=0
NA_COUNT=0
FAILED_TESTS=()

run_test() {
  local name="$1"
  local script="$2"
  local skip_live="${3:-false}"

  if [ "$skip_live" = "true" ]; then
    printf '%bNOT_APPLICABLE%b %s (exit=N/A)\n' "${YELLOW}" "${NC}" "$name"
    NA_COUNT=$((NA_COUNT + 1))
    return 0
  fi

  if [ ! -f "$script" ] || [ ! -x "$script" ]; then
    printf '%bFAIL%b %s (exit=127) - script not found or not executable\n' "${RED}" "${NC}" "$name"
    FAIL_COUNT=$((FAIL_COUNT + 1))
    FAILED_TESTS+=("$name")
    return 1
  fi

  local output
  local exit_code=0
  output=$(bash "$script" 2>&1) || exit_code=$?

  if [ "$exit_code" -eq 0 ]; then
    printf '%bPASS%b %s (exit=0)\n' "${GREEN}" "${NC}" "$name"
    PASS_COUNT=$((PASS_COUNT + 1))
  else
    printf '%bFAIL%b %s (exit=%d)\n' "${RED}" "${NC}" "$name" "$exit_code"
    FAIL_COUNT=$((FAIL_COUNT + 1))
    FAILED_TESTS+=("$name")
    # Print last few lines of output for failed tests
    echo "$output" | tail -5 | sed 's/^/  /'
  fi
}

echo "=== Offline Test Runner ==="
echo "Repository: $REPO_ROOT"
echo ""

# 1. golden-kernel.sh if present
if [ -f "${REPO_ROOT}/tests/golden-kernel.sh" ] && [ -x "${REPO_ROOT}/tests/golden-kernel.sh" ]; then
  run_test "golden-kernel.sh" "${REPO_ROOT}/tests/golden-kernel.sh"
else
  printf '%bNOT_APPLICABLE%b golden-kernel.sh (not present)\n' "${YELLOW}" "${NC}"
  NA_COUNT=$((NA_COUNT + 1))
fi

# 2. tests/v3.1/test-*.sh
for test_script in "${REPO_ROOT}/tests/v3.1"/test-*.sh; do
  [ -f "$test_script" ] || continue
  name="$(basename "$test_script")"
  if [ "$name" = "test-smoke-e2e.sh" ]; then
    run_test "$name" "$test_script" true
  else
    run_test "$name" "$test_script"
  fi
done

# 3. tests/policy-replay/test_replay.sh
# The replay test needs a live hook dir at $HOME/.claude/hooks. On a clean checkout
# (CI) use a disposable HOME seeded from the repo's hooks/ copy; never touch the real one.
if [ -f "${HOME}/.claude/hooks/l1-policy.py" ]; then
  run_test "test_replay.sh" "${REPO_ROOT}/tests/policy-replay/test_replay.sh"
elif [ -f "${REPO_ROOT}/hooks/l1-policy.py" ] && [ -f "${REPO_ROOT}/hooks/policy.toon" ]; then
  REPLAY_HOME="$(mktemp -d)"
  mkdir -p "${REPLAY_HOME}/.claude"
  cp -R "${REPO_ROOT}/hooks" "${REPLAY_HOME}/.claude/hooks"
  HOME="${REPLAY_HOME}" run_test "test_replay.sh" "${REPO_ROOT}/tests/policy-replay/test_replay.sh"
  rm -rf "${REPLAY_HOME}"
else
  run_test "test_replay.sh" "${REPO_ROOT}/tests/policy-replay/test_replay.sh" true
fi

# 4. tests/v3.2/test-*.sh (future offline tests)
for test_script in "${REPO_ROOT}/tests/v3.2"/test-*.sh; do
  [ -f "$test_script" ] || continue
  name="$(basename "$test_script")"
  run_test "$name" "$test_script"
done

echo ""
echo "=== Summary ==="
printf 'PASS: %d\n' "$PASS_COUNT"
printf 'FAIL: %d\n' "$FAIL_COUNT"
printf 'NOT_APPLICABLE: %d\n' "$NA_COUNT"

if [ "$FAIL_COUNT" -gt 0 ]; then
  echo ""
  echo "Failed tests:"
  for t in "${FAILED_TESTS[@]}"; do
    echo "  - $t"
  done
  exit 1
fi

exit 0