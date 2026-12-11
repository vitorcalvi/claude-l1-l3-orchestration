#!/usr/bin/env bash
# goldfish/review.sh DOC [REPO_DIR] [--lens security|impl]
# Zero-context reviewer ("goldfish"): a fresh headless Sonnet that sees ONLY DOC (+ read-only access to REPO_DIR).
# Prints the reviewer's findings to stdout. No project settings, no CLAUDE.md, no user hooks (verified 2026-11-05:
# --setting-sources project from an empty dir loads neither). AUTO_DO_OFF=1 is set anyway as defense in depth.
set -euo pipefail

if [ $# -lt 1 ]; then
  echo "usage: review.sh DOC [REPO_DIR] [--lens security|impl]" >&2
  exit 2
fi

DOC="$1"
shift

[ -f "$DOC" ] || { echo "missing doc: $DOC" >&2; exit 2; }
# Never hand secret-looking files to a reviewer.
case "$(basename "$DOC")" in .env*|*secret*|*credential*|*.pem|*.key) echo "refusing secret-like file" >&2; exit 2;; esac

REPO=""
LENS=""

while [ $# -gt 0 ]; do
  case "$1" in
    --lens)
      shift
      [ $# -gt 0 ] || { echo "missing lens value" >&2; exit 2; }
      LENS="$1"
      shift
      ;;
    --lens=*)
      LENS="${1#--lens=}"
      shift
      ;;
    *)
      if [ -z "$REPO" ]; then
        REPO="$1"
        shift
      else
        echo "unexpected argument: $1" >&2
        exit 2
      fi
      ;;
  esac
done

if [ -n "$LENS" ]; then
  case "$LENS" in
    security|impl) ;;
    *) echo "invalid lens: $LENS (expected security or impl)" >&2; exit 2 ;;
  esac
fi

DOC="$(cd "$(dirname "$DOC")" && pwd)/$(basename "$DOC")"   # absolute before we cd away
[ -n "$REPO" ] && REPO="$(cd "$REPO" && pwd)"
WORK="$(mktemp -d)"

CHILDPIDS=()
cleanup() {
  trap - EXIT INT TERM
  for pid in ${CHILDPIDS[@]+"${CHILDPIDS[@]}"}; do
    kill "$pid" 2>/dev/null || true
  done
  [ -n "${WORK:-}" ] && rm -rf "$WORK"
}
trap cleanup EXIT INT TERM

cd "$WORK"

ADD=()
[ -n "$REPO" ] && ADD=(--add-dir "$REPO")

TIMEOUT_CMD=()
if command -v gtimeout >/dev/null 2>&1; then
  TIMEOUT_CMD=(gtimeout 600)
elif command -v timeout >/dev/null 2>&1; then
  TIMEOUT_CMD=(timeout 600)
fi

run_claude() {
  AUTO_DO_OFF=1 TERM=dumb ${TIMEOUT_CMD[@]+"${TIMEOUT_CMD[@]}"} claude -p --setting-sources project --model claude-sonnet-5-5 --effort medium \
      --permission-mode dontAsk --max-turns 12 --no-session-persistence \
      ${ADD[@]+"${ADD[@]}"} --allowedTools Read Grep Glob
}

build_prompt() {
  local lens="${1:-}"
  cat <<'PROMPT'
You are an independent reviewer with NO prior context. Review the design/plan document below.
Look only for: unstated assumptions, unclear or contradictory requirements, missing failure modes,
security/data-loss risks, and steps that do not follow from the code it references (read the referenced
source read-only to check). Do not praise; do not rewrite the document.
Print every finding as plain text in your final reply. Do not use any tool to report findings; tools are only for reading the referenced source.
Output at most 12 findings. Each finding has these fields: id, severity, where, problem, fix.
- id is a per-run label F1, F2, and so on. It is only a label for this run.
- severity is one of Blocker, Major, Nit. Blocker means the design cannot be implemented safely or correctly as written. Major means a likely defect or a missing failure mode. Nit means minor.
- where is a file and line from the referenced source, or a section name of the document.
- problem: description of the issue.
- fix: concrete fix.
PROMPT

  if [ "$lens" = "security" ]; then
    echo
    echo "Focus on authorization, secrets handling, injection, destructive or irreversible operations, and data loss."
  elif [ "$lens" = "impl" ]; then
    echo
    echo "Focus on implementation readiness: ambiguous steps, missing interfaces, ordering and dependency gaps, acceptance criteria that cannot be tested."
  fi

  echo "End with one line: VERDICT approve or VERDICT revise."
  echo "--- DOCUMENT START ---"
  cat "$DOC"
  echo
  echo "--- DOCUMENT END ---"
}

if [ -z "$LENS" ]; then
  build_prompt "" | run_claude > "$WORK/general.out"
  [ -f "$WORK/general.out" ] && cat "$WORK/general.out"
  if [ ! -f "$WORK/general.out" ] || ! grep -qE 'F[0-9]+' "$WORK/general.out"; then
    echo "warning: reviewer returned no finding labels (general)" >&2
  fi
else
  build_prompt "" > "$WORK/prompt_general.txt"
  build_prompt "$LENS" > "$WORK/prompt_lens.txt"

  run_claude < "$WORK/prompt_general.txt" > "$WORK/general.out" 2> "$WORK/general.err" &
  PID_GEN=$!
  CHILDPIDS+=("$PID_GEN")

  run_claude < "$WORK/prompt_lens.txt" > "$WORK/lens.out" 2> "$WORK/lens.err" &
  PID_LENS=$!
  CHILDPIDS+=("$PID_LENS")

  STATUS_GEN=0
  wait "$PID_GEN" || STATUS_GEN=$?

  STATUS_LENS=0
  wait "$PID_LENS" || STATUS_LENS=$?

  echo "=== general ==="
  [ -f "$WORK/general.out" ] && cat "$WORK/general.out"
  if [ ! -f "$WORK/general.out" ] || ! grep -qE 'F[0-9]+' "$WORK/general.out"; then
    echo "warning: reviewer returned no finding labels (general)" >&2
  fi

  echo "=== lens:$LENS ==="
  [ -f "$WORK/lens.out" ] && cat "$WORK/lens.out"
  if [ ! -f "$WORK/lens.out" ] || ! grep -qE 'F[0-9]+' "$WORK/lens.out"; then
    echo "warning: reviewer returned no finding labels (lens $LENS)" >&2
  fi

  if [ "$STATUS_GEN" -ne 0 ] || [ "$STATUS_LENS" -ne 0 ]; then
    if [ "$STATUS_GEN" -ne 0 ]; then
      echo "general reviewer failed" >&2
      [ -s "$WORK/general.err" ] && cat "$WORK/general.err" >&2
    fi
    if [ "$STATUS_LENS" -ne 0 ]; then
      echo "lens:$LENS reviewer failed" >&2
      [ -s "$WORK/lens.err" ] && cat "$WORK/lens.err" >&2
    fi
    exit 1
  fi
fi
