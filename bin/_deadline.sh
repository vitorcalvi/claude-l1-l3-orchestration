#!/bin/bash
# Portable deadline helper (bash 3.2). Source it: . _deadline.sh
SSH_OPTS="-o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=5 -o ServerAliveCountMax=3"
export SSH_OPTS

# with_deadline SECS cmd... : run cmd, return 124 on timeout.
# Fail closed: with no timeout/gtimeout/perl, return 124 without running cmd.
with_deadline() {
  local secs="$1" rc
  shift
  if command -v timeout >/dev/null 2>&1; then
    timeout "${secs}" "$@"
    return $?
  elif command -v gtimeout >/dev/null 2>&1; then
    gtimeout "${secs}" "$@"
    return $?
  elif command -v perl >/dev/null 2>&1; then
    perl -e 'alarm shift; exec @ARGV or exit 127' "${secs}" "$@"
    rc=$?
    # killed by SIGALRM (128+14) -> 124
    [ "${rc}" -eq 142 ] && rc=124
    return "${rc}"
  fi
  echo "with_deadline: no timeout, gtimeout or perl; refusing to run" >&2
  return 124
}
