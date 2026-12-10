#!/bin/bash
set -euo pipefail

fail() {
  printf 'FAIL routing-drift: %s\n' "$1"
  exit 1
}

script_dir=$( (unset CDPATH; cd "$(dirname "$0")" && pwd -P) ) ||
  fail "cannot locate script directory"

root=""
selftest=1

while [ "$#" -gt 0 ]; do
  case "$1" in
    --no-selftest)
      selftest=0
      ;;
    -*)
      fail "unknown option: $1"
      ;;
    *)
      if [ -n "$root" ]; then
        fail "multiple root arguments"
      fi
      root=$1
      ;;
  esac
  shift
done

if [ -z "$root" ]; then
  root=$( (unset CDPATH; cd "${script_dir}/../.." && pwd -P) ) ||
    fail "cannot locate repository root"
fi

registry="${root}/docs/rules/routing-registry.toon"
routing="${root}/docs/rules/routing.md"
dispatch="${root}/skills/dispatch/SKILL.md"

[ -f "$registry" ] || fail "routing registry missing"
[ -f "$routing" ] || fail "routing.md missing"
[ -f "$dispatch" ] || fail "dispatch SKILL.md missing"

# Validate the actual TOON table rather than merely counting class names
# mentioned in comments. Every route must have six nonempty columns.
if ! awk '
  /^[[:space:]]*#/ { next }
  /^[[:space:]]*$/ { next }

  /^routes\[[0-9]+\][{]task_class,first_lane,escalate_to,gate,max_attempts,rule[}]:[[:space:]]*$/ {
    if (headers != 0) exit 1
    headers++
    header = $0
    sub(/^routes\[/, "", header)
    sub(/\].*$/, "", header)
    expected = header + 0
    next
  }

  /^[[:space:]]+[^[:space:]#]/ {
    if (headers != 1) exit 1
    line = $0
    sub(/^[[:space:]]+/, "", line)
    n = 1
    fields[n] = ""
    quoted = 0
    escaped = 0

    for (j = 1; j <= length(line); j++) {
      ch = substr(line, j, 1)
      if (escaped) {
        escaped = 0
      } else if (ch == "\\" && quoted) {
        escaped = 1
      } else if (ch == "\"") {
        quoted = !quoted
      } else if (ch == "," && !quoted) {
        n++
        fields[n] = ""
        continue
      }
      fields[n] = fields[n] ch
    }

    if (quoted || escaped || n != 6) exit 1

    for (i = 1; i <= 6; i++) {
      if (fields[i] ~ /^[[:space:]]*$/) exit 1
    }

    if (fields[1] !~ /^[a-z_]+$/) exit 1
    if (fields[5] !~ /^[0-9]+$/) exit 1

    seen[fields[1]]++
    rows++
    next
  }

  { exit 1 }

  END {
    if (headers != 1 || expected < 1 || rows != expected) exit 1

    required = "recon_bulk_read repo_lookup single_fix " \
      "mechanical_multi_file_edit multi_lane_wave coding_failover " \
      "plan_critique high_risk_design verification_gate " \
      "android_build coordinator"

    count = split(required, classes, " ")
    for (i = 1; i <= count; i++) {
      if (seen[classes[i]] != 1) exit 1
    }
  }
' "$registry"; then
  fail "invalid routes count, columns or required task classes"
fi

# Reject obsolete routing prohibitions across all rule Markdown files.
if grep -iEq \
  'no[[:space:]]+haiku|codex[[:space:]]+is[[:space:]]+banned|do[[:space:]]+not[[:space:]]+use[[:space:]]+agy' \
  "${root}"/docs/rules/*.md "$dispatch"; then
  fail "obsolete routing prohibition found"
fi

if ! grep -Fq 'routing-registry.toon' "$routing"; then
  fail "routing.md does not reference registry"
fi

if ! grep -Fq 'routing-registry.toon' "$dispatch"; then
  fail "dispatch SKILL.md does not reference registry"
fi

if [ "$selftest" -eq 1 ]; then
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/routing-drift.XXXXXXXX") ||
    fail "mktemp failed"
  trap 'rm -rf "$tmp"' EXIT

  mkdir -p "${tmp}/skills" ||
    fail "self-test directory creation failed"

  cp -R "${root}/docs" "${tmp}/docs" ||
    fail "self-test copy of docs failed"
  cp -R "${root}/skills/dispatch" "${tmp}/skills/dispatch" ||
    fail "self-test copy of dispatch failed"

  awk '
    /^  recon_bulk_read,/ {
      sub(/Bulk reading and reconnaissance/, "Bulk reading, reconnaissance")
    }
    { print }
  ' "${tmp}/docs/rules/routing-registry.toon" > "${tmp}/registry.new" ||
    fail "self-test registry mutation failed"
  mv "${tmp}/registry.new" "${tmp}/docs/rules/routing-registry.toon" ||
    fail "self-test registry replacement failed"

  if ! grep -Fq '"Bulk reading, reconnaissance without project code edits"' \
    "${tmp}/docs/rules/routing-registry.toon"; then
    fail "self-test: quoted-comma fixture not created"
  fi
  if ! bash "$0" "$tmp" --no-selftest >/dev/null 2>&1; then
    fail "self-test: quoted comma was rejected"
  fi

  printf '%s\n' 'No Haiku workers.' >> "${tmp}/docs/rules/routing.md"

  if bash "$0" "$tmp" --no-selftest >/dev/null 2>&1; then
    fail "self-test: planted drift was not detected"
  fi
fi

printf 'PASS routing-drift\n'
