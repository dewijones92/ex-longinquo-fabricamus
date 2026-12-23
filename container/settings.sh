: "${FREEZER_DIR:=/opt/claude-tools}"
: "${FREEZER_CACHE_HOME:=$HOME/.cache}"
: "${FREEZER_HEARTBEAT:=/var/lib/ex-longinquo/last-tick}"
: "${FREEZER_PAUSED_FLAG:=$FREEZER_CACHE_HOME/ex-longinquo/paused}"
: "${FREEZER_TICK_SECONDS:=60}"
: "${FREEZER_TICK_TIMEOUT_SECONDS:=100}"
: "${FREEZER_MAX_TICK_AGE_SECONDS:=180}"
: "${FREEZER_STALL_GRACE_SECONDS:=20}"
: "${INSTRUCTIONS_FILE:=/opt/ex-longinquo/agents/AGENTS.md}"
: "${ANTIGRAVITY_HOOKS_FILE:=/opt/ex-longinquo/agents/antigravity-hooks.json}"
: "${PHONE_OUTBOX:=$HOME/.phone-outbox}"
: "${T3_PORT:=3773}"
: "${CGROUP_FILE:=/proc/self/cgroup}"

log() {
  printf '%s ex-longinquo %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >&2
}

tell_phone() {
  local file
  file="$PHONE_OUTBOX/$(date +%s%3N)-freezer"
  if ! { mkdir -p "$PHONE_OUTBOX" && printf '%s\n' "$*" >"$file.part" && mv "$file.part" "$file.txt"; }; then
    log "WARNING: could not leave a message for the phone"
  fi
}

tick_age() {
  local finished
  finished=$(stat -c %Y "$FREEZER_HEARTBEAT" 2>/dev/null) || return 1
  echo $(($(date +%s) - finished))
}
