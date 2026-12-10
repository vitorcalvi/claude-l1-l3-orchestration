# Swarm v3.2-MIGHT: qualification status (UNQUALIFIED DRAFT)

Base private HEAD: 2dea9ae (v3.1). Candidate private HEAD: see qualification-report.json.
Verdict: **PARTIAL. Offline gates PASS; live/runtime gates NOT_RUN. Not a verified v3.2 release.**

## Reproduce (clean checkout, no credentials)
    git clone <repo> && cd <repo> && git checkout feature/might-v3.2-public
    bash tests/v3.2/run-offline.sh     # expect PASS 8, FAIL 0, golden-kernel NOT_APPLICABLE
    bash scripts/scan.sh && bash scripts/secret-scan.sh   # both must pass

## What changed vs v3.1
- bin/receipt: atomic writes, invalid-receipt handling; v3.1 exit-code contract kept (test-receipt.sh)
- scripts/secret-scan.sh: fail-closed, redacted output; fixes a false-PASS where secrets only in the staged diff were lost in a pipe subshell, and a per-line-grep slowdown (>2 min -> <1 s)
- tests/v3.2/run-offline.sh: single runner, numeric exit codes, PASS/FAIL/NOT_APPLICABLE; policy replay runs on a disposable HOME
- .github/workflows/qualify.yml: offline-only Linux+macOS CI (no secrets, read-only token)
- docs/rules/routing.md, SKILL.md: stale-text fixes

## Not done / unqualified (honest list)
- Reverted, unverified worker edits: bin/code-lane, bin/swarm-bench, bin/verify-wave, bin/token-report, trim-skills, goldfish review.sh, replay.py, run_eval.py. Workers timed out before tests passed.
- Quarantined new tests that failed or hung: code-lane (hangs), swarm-bench case, verify-wave timeout/false-PASS, token-report sandbox, trim-skills invalid JSON, policy-replay path, autonomy-eval dry-run. Each is an open lead, not a confirmed defect.
- NOT_RUN: BrowserMCP/ChatGPT lifecycle, duplicate-submission and reconciliation, concurrency 1/2/4/8 + 16 queued, proxy 1/2/4/8/10, 4x8 soak, crash/stale-lock injection, performance benchmarks, Android routing, rollback drill on live state.

## Rollback
Public: close the PR / delete branch feature/might-v3.2-public (main untouched). Private: `git checkout autonomy-gaps-2026-11-10` (baseline 2dea9ae); candidate lives on swarm-v3.2-qualification.
