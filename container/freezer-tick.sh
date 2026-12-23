#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$here/settings.sh"

if pkill -TERM -u "$(id -u)" -f -- "$FREEZER_DIR/claude-usage-monitor\.ts --hold="; then
  log "stopped watching for new sessions: this run decides again"
fi

mkdir -p "$(dirname "$FREEZER_PAUSED_FLAG")"
output=$(mktemp)
trap 'rm -f "$output"' EXIT

status=0
timeout --kill-after=10 "$FREEZER_TICK_TIMEOUT_SECONDS" "$here/freezer.sh" >"$output" 2>&1 || status=$?
cat "$output" >&2

if [ "$status" -eq 124 ] || [ "$status" -eq 137 ]; then
  log "freezer tick failed: still running after ${FREEZER_TICK_TIMEOUT_SECONDS}s, so it was stopped (status $status)"
  exit 1
fi
if [ "$status" -ne 0 ]; then
  log "freezer tick failed: it exited with status $status"
  exit 1
fi
if ! grep -Eq '^[0-9:]{8} [a-z]+ +monitor tick\.start .*pauseThreshold=98( |$)' "$output"; then
  log "freezer tick failed: tick.start did not report pauseThreshold=98"
  exit 1
fi
if ! grep -Eq '^[0-9:]{8} [a-z]+ +monitor tick\.(done|skipped) ' "$output"; then
  log "freezer tick failed: it logged neither tick.done nor tick.skipped"
  exit 1
fi
if grep -Eq '^[0-9:]{8} [a-z]+ +monitor tick\.done .*highestPercent=null( |$)' "$output"; then
  log "freezer tick failed: tick.done read no usage figure"
  exit 1
fi

if grep -Eq '^[0-9:]{8} [a-z]+ +monitor freeze\.done .*failed=[1-9]' "$output"; then
  touch "$FREEZER_PAUSED_FLAG"
  log "freezer tick failed: a running Claude could not be paused"
  exit 1
elif grep -Eq '^[0-9:]{8} [a-z]+ +monitor freeze\.done ' "$output"; then
  if grep -Eq '^[0-9:]{8} [a-z]+ +monitor kill\.breach ' "$output" && ! grep -qs limit "$FREEZER_PAUSED_FLAG"; then
    tell_phone "🧊 Claude is paused, so that it does not use paid credits. It carries on by itself after the limit resets."
    echo limit >"$FREEZER_PAUSED_FLAG"
  fi
  touch "$FREEZER_PAUSED_FLAG"
elif grep -Eq '^[0-9:]{8} [a-z]+ +monitor (tick|thaw)\.done ' "$output"; then
  if grep -qs limit "$FREEZER_PAUSED_FLAG"; then
    tell_phone "▶️ Claude is running again."
  fi
  rm -f "$FREEZER_PAUSED_FLAG"
fi

touch "$FREEZER_HEARTBEAT"
