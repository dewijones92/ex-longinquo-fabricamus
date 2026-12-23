#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$here/settings.sh"

refuse() {
  log "REFUSING TO START T3: $*"
  exit 1
}

drop_api_keys() {
  local name
  local -a found=()
  for name in $(compgen -e); do
    case "$name" in
      ANTHROPIC_* | CLAUDE_CODE_USE_* | CLAUDE_CODE_OAUTH_TOKEN | AWS_* | GOOGLE_* | GEMINI_* | OPENAI_*)
        found+=("$name")
        unset "$name"
        ;;
    esac
  done
  log "API key and provider variables removed: ${found[*]:-none were set}"
}

link_instructions() {
  local link=$1
  local aside
  mkdir -p "$(dirname "$link")" || refuse "could not create the folder for $link"
  if [ "$(readlink "$link" || true)" = "$INSTRUCTIONS_FILE" ]; then
    log "instructions already linked: $link"
    return
  fi
  if [ -e "$link" ] || [ -L "$link" ]; then
    aside="$link.before-ex-longinquo.$(date -u +%Y%m%dT%H%M%SZ)"
    while [ -e "$aside" ] || [ -L "$aside" ]; do
      aside="$aside.again"
    done
    mv --no-target-directory "$link" "$aside" || refuse "could not move $link aside"
    log "moved the existing $link aside to $aside"
  fi
  ln --symbolic --no-target-directory "$INSTRUCTIONS_FILE" "$link" || refuse "could not link $link"
  log "instructions linked: $link -> $INSTRUCTIONS_FILE"
}

share_antigravity() {
  local config=$1
  local target
  mkdir -p "$config" || return 0
  if ln --symbolic --force --no-target-directory "$ANTIGRAVITY_HOOKS_FILE" "$config/hooks.json"; then
    log "phone alerts linked: $config/hooks.json"
  else
    log "WARNING: no phone alerts from Antigravity, could not link $config/hooks.json"
  fi
  [ "$config" != "$HOME/.gemini/config" ] || return 0
  for target in config/plugins:config/plugins antigravity-cli/plugin_data:antigravity-acp/plugin_data antigravity-cli/plugin_bin:antigravity-acp/plugin_bin; do
    share_folder "$HOME/.gemini/${target%%:*}" "$(dirname "$config")/${target#*:}"
  done
}

share_folder() {
  local real=$1
  local link=$2
  [ "$(readlink "$link" || true)" != "$real" ] || return 0
  if [ -e "$link" ] || [ -L "$link" ]; then
    log "WARNING: $link is already there, so T3's Antigravity does not share $real"
  elif mkdir -p "$real" "$(dirname "$link")" && ln --symbolic --no-target-directory "$real" "$link"; then
    log "shared with T3's Antigravity: $link -> $real"
  else
    log "WARNING: could not share $real with T3's Antigravity"
  fi
}

freezer_is_ticking() {
  local age
  age=$(tick_age) || return 1
  [ "$age" -ge 0 ] && [ "$age" -lt $((FREEZER_MAX_TICK_AGE_SECONDS + FREEZER_STALL_GRACE_SECONDS)) ]
}

stop_children() {
  kill -TERM "$t3_pid" "$loop_pid" 2>/dev/null || true
  for _ in {1..40}; do
    kill -0 "$t3_pid" 2>/dev/null || return 0
    sleep 0.25
  done
  log "T3 was still running after 10s and will be killed with the container"
}

[ "$(id -u)" -ne 0 ] || refuse "running as root"
drop_api_keys
[ -f "$FREEZER_DIR/claude-usage-monitor.ts" ] || refuse "there is no freezer in $FREEZER_DIR"
log "freezer version: $(cat "$FREEZER_DIR/VERSION" 2>/dev/null || echo unknown)"
cgroup=$(sed -n 's/^0:://p' "$CGROUP_FILE") || refuse "could not read $CGROUP_FILE"
[ -z "$cgroup" ] || [ "$cgroup" = / ] \
  || refuse "the container needs its own cgroup namespace, or the freezer pauses nothing (cgroup is $cgroup)"
[ -f "$INSTRUCTIONS_FILE" ] || refuse "the instructions file $INSTRUCTIONS_FILE is missing"
link_instructions "$HOME/.claude/CLAUDE.md"
link_instructions "$HOME/.gemini/AGENTS.md"
share_antigravity "$HOME/.gemini/config"
for provider in "$HOME"/.t3/userdata/providers/antigravity/*/; do
  [ ! -d "$provider" ] || share_antigravity "${provider}config"
done

rm -f "$FREEZER_HEARTBEAT" "$FREEZER_PAUSED_FLAG" "$FREEZER_CACHE_HOME/claude-usage/plan-limits.json"
"$here/freezer-tick.sh" || refuse "the first freezer run did not pass"
log "the first freezer run passed: pausing at 98%, checking every ${FREEZER_TICK_SECONDS}s"

stopping=
trap 'stopping=yes' TERM INT
"$here/freezer-loop.sh" &
loop_pid=$!
t3 serve --host 0.0.0.0 --port "$T3_PORT" &
t3_pid=$!
log "started T3 on port $T3_PORT (pid $t3_pid) and the freezer loop (pid $loop_pid)"

while [ -z "$stopping" ] && kill -0 "$t3_pid" 2>/dev/null && kill -0 "$loop_pid" 2>/dev/null; do
  if ! freezer_is_ticking; then
    log "the freezer has stalled (last good tick: $(tick_age || echo never)s ago), stopping T3 so that Docker restarts the container"
    kill -KILL "$loop_pid" 2>/dev/null || true
    stop_children
    exit 1
  fi
  sleep 1
done

if [ -n "$stopping" ]; then
  log "asked to stop"
  stop_children
  exit 143
fi
status=0
if kill -0 "$loop_pid" 2>/dev/null; then
  wait "$t3_pid" || status=$?
  log "T3 exited (status $status), stopping so that Docker restarts the container"
else
  wait "$loop_pid" || status=$?
  log "the freezer loop died (status $status), stopping T3 so that Docker restarts the container"
fi
stop_children
exit 1
