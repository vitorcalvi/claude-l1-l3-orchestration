#!/bin/bash
# Portable deadline helper (bash 3.2). Source it: . _deadline.sh
SSH_OPTS="-o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=5 -o ServerAliveCountMax=3"
export SSH_OPTS

# with_deadline SECS cmd... : run cmd in its OWN process group; on timeout kill the whole group
# (TERM, then KILL after 2s) and return 124. Descendants that inherited stdout/stderr are killed too,
# so a downstream pipe reaches EOF promptly. Leftover group members are also cleaned after a normal exit.
# Preferred: python3 (group-aware). Fallbacks (direct child only): timeout, gtimeout, perl.
# Fail closed: with none of them available, return 124 without running cmd.
with_deadline() {
  local secs="$1" rc
  shift
  if command -v python3 >/dev/null 2>&1; then
    python3 -I -c '
import os, signal, subprocess, sys, time
secs = float(sys.argv[1])
p = subprocess.Popen(sys.argv[2:], start_new_session=True)
def kill_group(sig):
    try:
        os.killpg(p.pid, sig)
    except (ProcessLookupError, PermissionError):
        pass
def on_term(signum, frame):
    kill_group(signal.SIGTERM)
    time.sleep(0.5)
    kill_group(signal.SIGKILL)
    sys.exit(128 + signum)
signal.signal(signal.SIGTERM, on_term)
signal.signal(signal.SIGINT, on_term)
try:
    rc = p.wait(timeout=secs)
    kill_group(signal.SIGKILL)  # reap orphans left by the finished command
    sys.exit(rc if rc >= 0 else 128 - rc)
except subprocess.TimeoutExpired:
    kill_group(signal.SIGTERM)
    try:
        p.wait(timeout=2)
    except subprocess.TimeoutExpired:
        pass
    kill_group(signal.SIGKILL)
    p.wait()
    sys.exit(124)
' "${secs}" "$@"
    return $?
  elif command -v timeout >/dev/null 2>&1; then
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
  echo "with_deadline: no python3, timeout, gtimeout or perl; refusing to run" >&2
  return 124
}
