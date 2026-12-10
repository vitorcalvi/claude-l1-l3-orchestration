#!/usr/bin/env bash
# swarm-integrate: lock/branch/worktree keys must include a canonical repo key (static contract check).
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
F="$ROOT/bin/swarm-integrate"; [ -f "$F" ] || { echo "NOT_APPLICABLE test-integrate-keys"; exit 0; }
fail() { echo "FAIL test-integrate-keys: $*"; exit 1; }
grep -q 'rev-parse --show-toplevel' "$F" || fail "REPO not canonical git root"
grep -q 'GIT_LOCK="git-${REPO_NAME}-${REPO_KEY}"' "$F" || fail "lock not keyed by repo"
grep -q 'INTEG_BRANCH="integration/${SESSION_ID}-${REPO_KEY}"' "$F" || fail "branch not keyed by repo"
grep -q 'INTEG_WT="${WT_ROOT}/${SESSION_ID}-${REPO_KEY}-integration"' "$F" || fail "worktree not keyed by repo"
grep -qi zeroclaw "$F" && fail "zeroclaw reference returned"
echo "PASS test-integrate-keys"
