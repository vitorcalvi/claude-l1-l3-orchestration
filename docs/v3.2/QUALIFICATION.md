# Swarm v3.2-MIGHT: qualification status (UNQUALIFIED DRAFT)

Base private HEAD: 2dea9ae (v3.1). Candidate private HEAD: see qualification-report.json.
Verdict: **PARTIAL. Offline gates PASS; live/runtime gates NOT_RUN. Not a verified v3.2 release.**

## Reproduce (clean checkout, no credentials)
    git clone <repo> && cd <repo> && git checkout feature/might-v3.2-public
    bash tests/v3.2/run-offline.sh     # expect PASS 14 or more, FAIL 0, golden-kernel NOT_APPLICABLE
    bash scripts/scan.sh && bash scripts/secret-scan.sh   # both must pass

## What changed vs v3.1
- bin/receipt: atomic writes, invalid-receipt handling; v3.1 exit-code contract kept (test-receipt.sh)
- scripts/secret-scan.sh: fail-closed, redacted output; fixes a false-PASS where secrets only in the staged diff were lost in a pipe subshell, and a per-line-grep slowdown (>2 min -> <1 s)
- tests/v3.2/run-offline.sh: single runner, numeric exit codes, PASS/FAIL/NOT_APPLICABLE; policy replay runs on a disposable HOME
- .github/workflows/qualify.yml: offline-only Linux+macOS CI (no secrets, read-only token)
- bin/verify-wave, bin/code-lane: local gates and coding engines now bounded by deadlines (SWARM_VERIFY_GATE_DEADLINE, CODE_LANE_TIMEOUT, default 1800s). Baseline hung forever on a stuck gate/engine (reproduced by negative control); tests/v3.2/test-deadlines.sh covers both
- bin/_deadline.sh, bin/_swarm-lib.sh now tracked (required by the above)
- docs/rules/routing.md, SKILL.md: stale-text fixes

## Not done / unqualified (honest list)
- Reverted, unverified worker edits (deadline fix above was re-done minimally): bin/swarm-bench, bin/token-report, trim-skills, goldfish review.sh, replay.py, run_eval.py. Workers timed out before tests passed.
- Quarantined new tests that failed or hung: code-lane (hangs; root cause = no deadline, now fixed), swarm-bench case, token-report sandbox, trim-skills invalid JSON, policy-replay path, autonomy-eval dry-run. Each is an open lead, not a confirmed defect.
- NOT_RUN: BrowserMCP/ChatGPT lifecycle, duplicate-submission and reconciliation, concurrency 1/2/4/8 + 16 queued, proxy 1/2/4/8/10, 4x8 soak, crash/stale-lock injection, performance benchmarks, Android routing, rollback drill on live state.

## Rollback
Public: close the PR / delete branch feature/might-v3.2-public (main untouched). Private: `git checkout autonomy-gaps-2026-11-10` (baseline 2dea9ae); candidate lives on swarm-v3.2-qualification.

## Known remaining behavior
- verify-wave prints 'ALL MECHANICAL GATES PASSED' when a repo has no tsc/lint/test gates (vacuous). Overall verdict still fails closed because a missing semantic reviewer is FAIL, but the message is misleading. Not yet changed.

## Done since first draft
- verify-wave SKIPPED/zero-gate FAIL; lab-ask send journal (exit 8); stub-based policy-replay test dropped on purpose (tested a fake hook).

## Next (advisor-recommended)
- Browser send-intent journal (created, composer_verified, send_intent, sent_observed, reply_complete, reconciled); never resend after send_intent; reconcile by counting user turns carrying the job marker (==1).
- Live gate: max 4 tabs, 20 jobs, 30 min, stop on provider limit.

## Live evidence (2026-12-10, ChatGPT over BrowserMCP, 1 tab, 2 jobs)
- Normal send: rc=0, journal reply_complete. Re-run same job id: exit 8, nothing sent. kill -9 after send: journal sent_observed; re-run: exit 8.
- NOT verified: user-turn count in the chat transcript; concurrency, soak, crash of lab-fan itself.
- Concurrency (ChatGPT, trivial prompts, 1 run per level): N=1/2/4/8 -> 11/13/14/21 s wall, 15/15 OK and all replies correct, 15 journals for 15 jobs (zero duplicate sends). Small sample; not p95/p99.
- Queue 16 over 8 slots: 16/16 OK, 51 s. Compact soak 4 tabs x 32 jobs: 32/32 OK, 101 s. Latency over 56 jobs: p50 13.7 s, p95 26.4 s, p99 31.8 s (trivial prompts, single run).
- lab-fan kill -9 mid-run: 7 lab-ask orphans finished; rerun refused all 8 (rc 8); 8 journals for 8 jobs (no duplicates). Found and fixed: rerun truncated finished replies to 0 bytes.
- Long-answer truncation probe: 8/8 complete; the earlier truncation remains unreproduced.
- Stale-lock test and existing hook suites PASS.
- Truncation root cause found and fixed: virtualized CodeMirror code blocks (see docs/v3.2/patches/turn_state-codemirror-expand.diff). Probe: 4/4 code replies were 573-945 B before (cut after f6), 5-8 KB with def f30 after.
- lab-fan now terminates its children on SIGTERM/SIGINT; lab-ask refuses to send if orphaned.
- Hook audit (chunked ChatGPT): findings recorded in qualification-report.json, hooks left unmodified for owner decision.
- Soak (~29 min total, 4 tabs): 108 jobs, 106 OK, 2 timeouts in one batch overlapping other lab load; idle re-run 64/64 OK; 0 truncated replies; latency p50 14.9 s, p95 37.0 s, p99 59.3 s.
