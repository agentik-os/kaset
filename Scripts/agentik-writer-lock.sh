#!/usr/bin/env bash

set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: Scripts/agentik-writer-lock.sh <acquire|release|status|check> [--session ID] [--force]

One session at a time may commit to main, push and install Kaset (plan item P0-4).
The lock file's first line is the session id that holds it.

  acquire   take the lock for this session (refreshes it if this session already holds it)
  release   give the lock back (only the holder may release it)
  status    print who holds the lock, since when, and whether it is stale
  check     exit 0 only if this session holds the lock

Options:
  --session ID  the session id (default: KASET_WRITER_SESSION)
  --force       with acquire or release: take over or remove a STALE lock held by
                another session; a fresh lock is never overridden

Environment:
  KASET_WRITER_LOCK              lock file (default: ~/.agentik/kaset-writer.lock)
  KASET_WRITER_SESSION           session id
  KASET_WRITER_LOCK_STALE_HOURS  age after which a lock is stale (default: 12)

acquire and release run behind a short mutex (<lock>.mutex) so a takeover, a
refresh and a release never interleave.

Exit codes: 0 ok, 2 usage error, 3 held by another session, 4 no lock (check),
5 mutex busy.
USAGE
}

COMMAND=""
SESSION=${KASET_WRITER_SESSION:-}
FORCE=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    acquire|release|status|check)
      [[ -z "$COMMAND" ]] || { echo "Only one command at a time." >&2; usage >&2; exit 2; }
      COMMAND=$1 ;;
    --session)
      [[ $# -ge 2 ]] || { echo "--session needs a value." >&2; exit 2; }
      SESSION=$2; shift ;;
    --session=*) SESSION=${1#--session=} ;;
    --force) FORCE=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

[[ -n "$COMMAND" ]] || { usage >&2; exit 2; }

LOCK=${KASET_WRITER_LOCK:-$HOME/.agentik/kaset-writer.lock}
STALE_HOURS=${KASET_WRITER_LOCK_STALE_HOURS:-12}
[[ "$STALE_HOURS" =~ ^[0-9]+$ ]] || { echo "KASET_WRITER_LOCK_STALE_HOURS must be a whole number." >&2; exit 2; }

if [[ "$COMMAND" != "status" ]]; then
  [[ -n "$SESSION" ]] || { echo "No session id: pass --session ID or set KASET_WRITER_SESSION." >&2; exit 2; }
  [[ "$SESSION" =~ ^[A-Za-z0-9._:@-]+$ ]] || { echo "Session id may only use letters, digits and . _ : @ -" >&2; exit 2; }
fi

now() { date +%s; }

owner() { head -n 1 "$LOCK" | tr -d '[:space:]'; }

acquired_at() {
  local value
  value=$(sed -n 's/^acquired=//p' "$LOCK" | head -n 1)
  if [[ "$value" =~ ^[0-9]+$ ]]; then
    printf '%s\n' "$value"
  else
    stat -f %m "$LOCK" 2>/dev/null || stat -c %Y "$LOCK"
  fi
}

age_seconds() { echo $(( $(now) - $(acquired_at) )); }

is_stale() { [[ $(age_seconds) -ge $(( STALE_HOURS * 3600 )) ]]; }

describe() {
  local age hours
  age=$(age_seconds)
  hours=$(( age / 3600 ))
  printf "'%s' since %s (%sh ago)" "$(owner)" "$(date -r "$(acquired_at)" '+%Y-%m-%d %H:%M:%S' 2>/dev/null || acquired_at)" "$hours"
}

write_lock() {
  local dir tmp
  dir=$(dirname "$LOCK")
  mkdir -p "$dir"
  tmp=$(mktemp "$dir/.kaset-writer.XXXXXX")
  printf '%s\nacquired=%s\nhost=%s\npid=%s\n' "$SESSION" "$(now)" "$(hostname -s 2>/dev/null || hostname)" "$PPID" >"$tmp"
  if [[ "${1:-}" == "replace" ]]; then
    mv -f "$tmp" "$LOCK"
  elif ! ln "$tmp" "$LOCK" 2>/dev/null; then
    rm -f "$tmp"
    return 1
  else
    rm -f "$tmp"
  fi
}

MUTEX="$LOCK.mutex"
MUTEX_STALE_SECONDS=30

mtime() { stat -f %m "$1" 2>/dev/null || stat -c %Y "$1" 2>/dev/null || now; }

take_mutex() {
  mkdir -p "$(dirname "$LOCK")"
  local tries=0
  until mkdir "$MUTEX" 2>/dev/null; do
    if [[ -d "$MUTEX" ]] && (( $(now) - $(mtime "$MUTEX") >= MUTEX_STALE_SECONDS )); then
      mv "$MUTEX" "$MUTEX.stale.$$" 2>/dev/null && rm -rf "$MUTEX.stale.$$"
      continue
    fi
    tries=$((tries + 1))
    if (( tries >= 400 )); then
      echo "Writer lock is busy ($MUTEX); try again."
      exit 5
    fi
    sleep 0.05
  done
  trap 'rmdir "$MUTEX" 2>/dev/null || true' EXIT
}

if [[ "$COMMAND" == "acquire" || "$COMMAND" == "release" ]]; then
  take_mutex
fi

case "$COMMAND" in
  status)
    if [[ ! -f "$LOCK" ]]; then
      echo "free: no writer lock at $LOCK"
    elif is_stale; then
      echo "held by $(describe), stale (older than ${STALE_HOURS}h): another session may take it with --force"
    else
      echo "held by $(describe)"
    fi
    ;;
  check)
    if [[ ! -f "$LOCK" ]]; then
      echo "No writer lock at $LOCK; only the session holding it may write to main, push or install."
      exit 4
    fi
    if [[ "$(owner)" != "$SESSION" ]]; then
      echo "Writer lock belongs to '$(owner)', not this session ('$SESSION')."
      exit 3
    fi
    echo "This session ('$SESSION') holds the writer lock."
    ;;
  acquire)
    if [[ ! -f "$LOCK" ]] && write_lock; then
      echo "Writer lock acquired by '$SESSION' ($LOCK)."
      exit 0
    fi
    if [[ "$(owner)" == "$SESSION" ]]; then
      write_lock replace
      echo "Writer lock refreshed for '$SESSION'."
      exit 0
    fi
    if is_stale; then
      if [[ "$FORCE" -eq 1 ]]; then
        previous=$(describe)
        write_lock replace
        echo "Stale writer lock held by $previous taken over by '$SESSION'."
        exit 0
      fi
      echo "Writer lock is held by $(describe) and is stale; rerun with --force to take it over."
      exit 3
    fi
    echo "Writer lock is held by $(describe); refusing. --force only overrides a lock older than ${STALE_HOURS}h."
    exit 3
    ;;
  release)
    if [[ ! -f "$LOCK" ]]; then
      echo "No writer lock at $LOCK; nothing to release."
      exit 0
    fi
    if [[ "$(owner)" == "$SESSION" ]]; then
      rm -f "$LOCK"
      echo "Writer lock released by '$SESSION'."
      exit 0
    fi
    if [[ "$FORCE" -eq 1 ]] && is_stale; then
      previous=$(describe)
      rm -f "$LOCK"
      echo "Stale writer lock held by $previous removed by '$SESSION'."
      exit 0
    fi
    echo "Writer lock is held by $(describe), not '$SESSION'; refusing to release it."
    exit 3
    ;;
esac
