#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$here/settings.sh"

wait_for_next_tick() {
  local until=$((SECONDS + $1))
  if [ -e "$FREEZER_PAUSED_FLAG" ]; then
    log "Claude is paused: watching for new sessions for ${1}s"
    timeout --kill-after=5 $(($1 + 10)) "$here/freezer.sh" "--hold=$1" \
      || log "watching for new sessions ended early or missed one (status $?)"
  fi
  if [ "$SECONDS" -lt "$until" ]; then
    sleep $((until - SECONDS))
  fi
}

wait_seconds=$FREEZER_TICK_SECONDS
while true; do
  wait_for_next_tick "$wait_seconds"
  started=$SECONDS
  if ! "$here/freezer-tick.sh"; then
    age=$(tick_age)
    log "last good freezer tick was ${age}s ago, the limit is ${FREEZER_MAX_TICK_AGE_SECONDS}s"
    if [ "$age" -ge "$FREEZER_MAX_TICK_AGE_SECONDS" ]; then
      log "freezer loop giving up: Claude is running without a working freezer"
      exit 1
    fi
  fi
  wait_seconds=$((FREEZER_TICK_SECONDS - (SECONDS - started)))
  if [ "$wait_seconds" -lt 1 ]; then
    wait_seconds=1
  fi
done
