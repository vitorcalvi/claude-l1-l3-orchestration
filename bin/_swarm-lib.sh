#!/usr/bin/env bash
# ~/.claude/bin/_swarm-lib.sh -- shared swarm primitives (source me). bash 3.2 compatible.
SWARM_HOME="${SWARM_HOME:-$HOME/.claude}"

swarm_session_id() {
  if [ -z "${SWARM_SESSION:-}" ]; then
    SWARM_SESSION="$(uuidgen | tr 'A-Z' 'a-z')"
    export SWARM_SESSION
  fi
  printf '%s\n' "$SWARM_SESSION"
}

swarm_run_dir() {
  local sid d
  sid="$(swarm_session_id)"
  d="$SWARM_HOME/run/$sid"
  mkdir -p "$d/receipts" "$d/logs"
  printf '%s\n' "$d"
}

swarm_job_id() {
  local ms hex
  ms="$(/usr/bin/python3 -c 'import time;print(int(time.time()*1000))')"
  hex="$(/usr/bin/python3 -c 'import secrets;print(secrets.token_hex(4))')"
  printf '%s-%s-%s\n' "$1" "$ms" "$hex"
}

swarm_atomic_write() {
  local path="$1" tmp
  tmp="$path.tmp.$$"
  cat > "$tmp" && mv "$tmp" "$path"
}

_swarm_pid_alive() { [ -n "$1" ] && kill -0 "$1" 2>/dev/null; }

# Try once to take a mkdir lock at $1 (pid file inside). 0 = acquired, 1 = held.
_swarm_mkdir_lock() {
  local dir="$1" pid age guard
  if mkdir "$dir" 2>/dev/null; then
    echo "$$" > "$dir/pid"
    return 0
  fi
  pid="$(cat "$dir/pid" 2>/dev/null || true)"
  if [ -z "$pid" ]; then
    # owner may be between mkdir and pid write; only stale if old
    age=$(( $(date +%s) - $(stat -f %m "$dir" 2>/dev/null || echo "$(date +%s)") ))
    [ "$age" -gt 10 ] || return 1
  elif _swarm_pid_alive "$pid"; then
    return 1
  fi
  # stale: reclaim under a short guard so two waiters cannot delete a fresh lock
  guard="$dir.reclaim"
  if mkdir "$guard" 2>/dev/null; then
    pid="$(cat "$dir/pid" 2>/dev/null || true)"
    if [ -d "$dir" ] && { [ -z "$pid" ] || ! _swarm_pid_alive "$pid"; }; then
      rm -rf "$dir"
    fi
    if mkdir "$dir" 2>/dev/null; then
      echo "$$" > "$dir/pid"
      rmdir "$guard" 2>/dev/null
      return 0
    fi
    rmdir "$guard" 2>/dev/null
  else
    age=$(( $(date +%s) - $(stat -f %m "$guard" 2>/dev/null || echo "$(date +%s)") ))
    [ "$age" -gt 10 ] && rmdir "$guard" 2>/dev/null
  fi
  return 1
}

swarm_lock() {
  local name="$1" rc lockdir
  shift
  mkdir -p "$SWARM_HOME/locks"
  if command -v flock >/dev/null 2>&1; then
    ( flock 9; "$@" ) 9>"$SWARM_HOME/locks/$name.lock"
    return $?
  fi
  lockdir="$SWARM_HOME/locks/$name.lock.d"
  until _swarm_mkdir_lock "$lockdir"; do sleep 0.1; done
  "$@"
  rc=$?
  rm -rf "$lockdir"
  return "$rc"
}

swarm_lane_acquire() {
  local max="${SWARM_MAX_LANES:-14}" base="$SWARM_HOME/locks/lanes" n
  mkdir -p "$base"
  while :; do
    n=1
    while [ "$n" -le "$max" ]; do
      if _swarm_mkdir_lock "$base/slot-$n"; then
        printf '%s\n' "$n"
        return 0
      fi
      n=$((n + 1))
    done
    sleep 1
  done
}

swarm_lane_release() {
  local n="$1"
  case "$n" in ''|*[!0-9]*) return 2 ;; esac
  rm -rf "$SWARM_HOME/locks/lanes/slot-$n"
}

swarm_version() {
  printf '%s\n' "${SWARM_VERSION:-3}"
}

swarm_v31() {
  [ "${SWARM_VERSION:-}" = "3.1" ]
}

swarm_sub_acquire() {
  local model="$1" prio="${2:-normal}" max limit base n
  case "$model" in
    sonnet|haiku) model=sonnet; max="${SWARM_SUB_MAX_SONNET:-12}" ;; # haiku removed: alias
    *)      return 2 ;;
  esac
  limit="$max"
  [ "$prio" = repair ] || limit=$((max - ${SWARM_SUB_RESERVE_REPAIR:-2}))
  base="$SWARM_HOME/locks/sub-$model"
  mkdir -p "$base"
  while :; do
    n=1
    while [ "$n" -le "$limit" ]; do
      if _swarm_mkdir_lock "$base/slot-$n"; then
        printf '%s-%s\n' "$model" "$n"
        return 0
      fi
      n=$((n + 1))
    done
    sleep 0.1
  done
}

swarm_sub_release() {
  local token="$1" model slot
  case "$token" in ''|*[!-0-9a-z]*) return 2 ;; esac
  model="${token%-*}"
  slot="${token##*-}"
  case "$model" in sonnet) ;; *) return 2 ;; esac
  case "$slot" in ''|*[!0-9]*) return 2 ;; esac
  rm -rf "$SWARM_HOME/locks/sub-$model/slot-$slot"
}
