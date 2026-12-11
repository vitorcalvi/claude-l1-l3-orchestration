---
name: goldfish
description: Independent zero-context review of a high-risk design or plan (schema/contract change, migration, security, release, or multi-module design with real risk). Not for routine edits or small fixes.
---

# Goldfish review (Elephant-Goldfish pattern, headless)

You are the "elephant": you hold the context and write the design. A "goldfish" is a fresh headless
Sonnet that sees only the document and the source it references, so it cannot share your blind spots.

## When to use (gate)
Run it only when the change is one of: schema or API contract, data migration, security or auth,
release or signing path, or a design spanning several modules where a wrong assumption is expensive.
Skip it for routine fixes, small edits, docs, and anything you can verify with a test. Do not run it
on every task. ChatGPT plan critique (chatgpt-ask, TOON <=150 tokens) stays the cheap first pass; use
the goldfish when the design doc itself needs an independent read against the real code.

## How
1. Write the design to a file (never include secrets; the script refuses secret-like filenames).
2. `~/.claude/skills/goldfish/review.sh <design.md> [repo_dir] [--lens security|impl]` (run in the background if it may exceed 30s).
3. Triage every finding yourself. Each finding has `id`, `severity` (Blocker, Major, Nit), `where`, `problem`, and `fix`. Note that ids are per-run labels and are not stable across runs; the elephant verifies each `where` reference against the real file while triaging. Fix actionable ones in the design, reject the rest with a one-line reason. Do not just forward the findings to the owner and ask which to apply; apply the best-supported ones.
4. Record in the design: findings count, adopted vs rejected. Then implement.

## Lens
Use `--lens security` for security, release, or migration designs and `--lens impl` when implementation readiness is the doubt. Default is no lens. The lens adds one extra parallel reviewer.

## Rounds
Maximum 2 rounds. Round 1 is a review of the design. The elephant revises the design. Round 2 is a fresh review run on the revised document with no earlier findings passed in. The elephant matches round-2 findings to round-1 findings by meaning, not by id. Stop as soon as round 2 has no open Blocker or Major finding. Any Blocker or Major still open after round 2 goes into the final report as escalated. Never start a third round without the owner.

## Why it is safe
The reviewer runs from an empty temp dir with `--setting-sources project` (no CLAUDE.md, no user hooks),
read-only tools (Read, Grep, Glob), a 12-turn cap, and `AUTO_DO_OFF=1`. It cannot edit files or run commands.
