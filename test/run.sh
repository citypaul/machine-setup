#!/usr/bin/env bash
set -euo pipefail

BATS_CORE_VERSION="v1.14.0"
BATS_EXIT_GRACE_SECONDS=60

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BATS_BIN=${BATS_BIN:-$(command -v bats || true)}
if [ -z "$BATS_BIN" ]; then
  CACHE="$ROOT/.cache/bats-core"
  if [ ! -x "$CACHE/bin/bats" ]; then
    mkdir -p "$CACHE"
    curl -fsSL "https://github.com/bats-core/bats-core/archive/refs/tags/${BATS_CORE_VERSION}.tar.gz" | tar xz -C "$CACHE" --strip-components=1
  fi
  BATS_BIN="$CACHE/bin/bats"
fi
cd "$ROOT"
if [ $# -eq 0 ]; then set -- test; fi

grace=${MACHINE_SETUP_TEST_GRACE:-$BATS_EXIT_GRACE_SECONDS}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/machine-setup-run.XXXXXX")
mkfifo "$tmp/out"
"$BATS_BIN" --print-output-on-failure --timing "$@" > "$tmp/out" 2>&1 &
bats_pid=$!

kill_tree() {
  local child
  for child in $(pgrep -P "$1" 2>/dev/null); do kill_tree "$child"; done
  kill "$1" 2>/dev/null || true
}

descendants() {
  local child
  for child in $(pgrep -P "$1" 2>/dev/null); do
    echo "$child"
    descendants "$child"
  done
}

report_pipe_holders() {
  local p f pipe peer
  echo "run.sh: all $planned tests reported, but bats did not exit within ${grace}s: a process started by a test still holds its output (ADR 0001 F-41). Likely holders:" >&2
  # shellcheck disable=SC2009
  ps -eo pid,ppid,etime,command 2>/dev/null | grep -E '[g]pg-agent|[s]cdaemon|[k]eyboxd|[d]irmngr|[o]p daemon|[h]erdr|[T]ailscale' >&2 || echo "  (none of the usual daemons; check ps)" >&2
  echo "run.sh: processes holding the pipe bats is waiting on:" >&2
  if [ -d /proc/self/fd ]; then
    for p in $(descendants "$bats_pid"); do readlink "/proc/$p/fd/0" 2>/dev/null; done | grep '^pipe:' | sort -u | while read -r pipe; do
      for f in /proc/[0-9]*/fd/*; do [ "$(readlink "$f" 2>/dev/null)" = "$pipe" ] && { p=${f#/proc/}; echo "  pid ${p%%/*} fd ${f##*/} $(tr '\0' ' ' < "/proc/${p%%/*}/cmdline" 2>/dev/null | cut -c1-100)"; }; done
    done >&2
  elif command -v lsof >/dev/null 2>&1; then
    for p in $(descendants "$bats_pid"); do lsof -nP -a -p "$p" -d 0 2>/dev/null | awk 'NR > 1 && $5 == "PIPE" {sub(/^->/, "", $NF); print $NF}'; done | sort -u | while read -r peer; do
      lsof -nP 2>/dev/null | awk -v end="$peer" '$5 == "PIPE" && $6 == end {print "  " $1 " pid " $2 " fd " $4}'
    done >&2
  fi
}

trap 'kill_tree "$bats_pid"; rm -rf "$tmp"; exit 130' INT TERM
trap 'rm -rf "$tmp"' EXIT

exec 4< "$tmp/out"
planned=0 reported=0 hung=0
while :; do
  timed=0
  if [ "$planned" -gt 0 ] && [ "$reported" -ge "$planned" ]; then
    timed=1
    if IFS= read -r -t "$grace" line <&4; then rc=0; else rc=$?; fi
  else
    if IFS= read -r line <&4; then rc=0; else rc=$?; fi
  fi
  if [ "$rc" -ne 0 ]; then
    if [ "$timed" = 1 ]; then
      for _ in 1 2 3 4 5; do kill -0 "$bats_pid" 2>/dev/null || break; sleep 1; done
      if kill -0 "$bats_pid" 2>/dev/null; then hung=1; fi
    fi
    break
  fi
  printf '%s\n' "$line"
  case "$line" in
    1..*) planned=${line#1..} ;;
    "ok "*|"not ok "*) reported=$((reported + 1)) ;;
  esac
done

if [ "$hung" = 1 ]; then
  report_pipe_holders
  kill_tree "$bats_pid"
  exit 1
fi
wait "$bats_pid"
