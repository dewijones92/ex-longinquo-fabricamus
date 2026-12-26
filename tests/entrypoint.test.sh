#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
stubs=$root/tests/stubs
instructions=$root/agents/AGENTS.md

fail() {
  echo "    FAILED: $*"
  if [ -f "$sandbox/log" ]; then
    sed 's/^/    | /' "$sandbox/log"
  fi
  exit 1
}

set_up() {
  sandbox=$(mktemp -d)
  record=$sandbox/record
  home=$sandbox/home
  entrypoint_pid=
  server_pid=
  mkdir -p "$record" "$home" "$sandbox/state"
  cp -R "$stubs/freezer" "$sandbox/freezer"
  echo "0::/" >"$sandbox/cgroup"
}

clean_up() {
  if [ -n "$entrypoint_pid" ]; then
    kill -TERM "$entrypoint_pid" 2>/dev/null || true
    wait "$entrypoint_pid" 2>/dev/null || true
  fi
  if [ -n "$server_pid" ]; then
    kill -TERM "$server_pid" 2>/dev/null || true
  fi
  if [ -f "$record/t3-pid" ]; then
    kill -KILL "$(cat "$record/t3-pid")" 2>/dev/null || true
  fi
  rm -rf "${sandbox:?}"
}

freezer_mode() {
  echo "$1" >"$record/freezer-mode"
}

start() {
  env -i \
    PATH="$stubs:$PATH" \
    HOME="$home" \
    STUB_RECORD_DIR="$record" \
    FREEZER_DIR="$sandbox/freezer" \
    CGROUP_FILE="$sandbox/cgroup" \
    FREEZER_HEARTBEAT="$sandbox/state/last-tick" \
    FREEZER_PAUSED_FLAG="$sandbox/state/paused" \
    ANTIGRAVITY_HOOKS_FILE="$root/agents/antigravity-hooks.json" \
    INSTRUCTIONS_FILE="$instructions" \
    "$@" \
    "$root/container/entrypoint.sh" >"$sandbox/log" 2>&1 &
  entrypoint_pid=$!
}

wait_until_started() {
  for _ in {1..150}; do
    if [ -s "$record/t3-pid" ]; then
      return
    fi
    kill -0 "$entrypoint_pid" 2>/dev/null || fail "the entrypoint exited instead of starting T3"
    sleep 0.1
  done
  fail "T3 was not started within 15s"
}

wait_for_exit() {
  for _ in {1..250}; do
    if ! kill -0 "$entrypoint_pid" 2>/dev/null; then
      exit_status=0
      wait "$entrypoint_pid" || exit_status=$?
      entrypoint_pid=
      return
    fi
    sleep 0.1
  done
  fail "the entrypoint was still running after 25s"
}

stop() {
  kill -TERM "$entrypoint_pid"
  wait_for_exit
}

assert_logged() {
  grep -qF -- "$1" "$sandbox/log" || fail "the log does not say: $1"
}

assert_refused() {
  wait_for_exit
  [ "$exit_status" -ne 0 ] || fail "the entrypoint exited with 0"
  assert_logged "REFUSING TO START T3: $1"
  [ ! -e "$record/t3-pid" ] || fail "T3 was started"
}

assert_t3_gone() {
  local pid
  pid=$(cat "$record/t3-pid")
  for _ in {1..50}; do
    kill -0 "$pid" 2>/dev/null || return 0
    sleep 0.1
  done
  fail "T3 is still running"
}

assert_linked() {
  [ "$(readlink "$1")" = "$instructions" ] || fail "$1 does not link to the shared instructions"
}

last_tick() {
  tail -n 1 "$record/freezer-ticks.jsonl" | jq -r "$1"
}

test_starts_t3_after_a_good_first_tick() {
  start
  wait_until_started
  [ "$(cat "$record/t3-args")" = "serve --host 0.0.0.0 --port 3773" ] || fail "T3 arguments: $(cat "$record/t3-args")"
  [ "$(last_tick .pausePercent)" = 98 ] || fail "pause percent: $(last_tick .pausePercent)"
  [ "$(last_tick .pauseWhenBlind)" = 1 ] || fail "pause when blind: $(last_tick .pauseWhenBlind)"
  [ "$(last_tick .cacheHome)" = "$home/.cache" ] || fail "cache home: $(last_tick .cacheHome)"
  [ -f "$sandbox/state/last-tick" ] || fail "no heartbeat was written"
}

test_accepts_a_skipped_first_tick() {
  freezer_mode skipped
  start
  wait_until_started
  assert_logged "monitor tick.skipped"
}

test_refuses_without_the_freezer() {
  rm "$sandbox/freezer/claude-usage-monitor.ts"
  start
  assert_refused "there is no freezer in $sandbox/freezer"
}

test_refuses_without_its_own_cgroup_namespace() {
  echo "0::/system.slice/docker-abc.scope" >"$sandbox/cgroup"
  start
  assert_refused "the container needs its own cgroup namespace"
}

test_refuses_when_the_first_tick_logs_no_result() {
  freezer_mode silent
  start
  assert_refused "the first freezer run did not pass"
  assert_logged "it logged neither tick.done nor tick.skipped"
}

test_refuses_when_the_first_tick_crashes() {
  freezer_mode crash
  start
  assert_refused "the first freezer run did not pass"
  assert_logged "it exited with status 1"
}

test_refuses_when_the_first_tick_reports_done_but_fails() {
  freezer_mode crash-after-done
  start
  assert_refused "the first freezer run did not pass"
  assert_logged "it exited with status 3"
}

test_refuses_when_the_first_tick_hangs() {
  freezer_mode hang
  start FREEZER_TICK_TIMEOUT_SECONDS=2
  assert_refused "the first freezer run did not pass"
  assert_logged "still running after 2s"
}

test_refuses_a_99_percent_threshold() {
  freezer_mode threshold-99
  start
  assert_refused "the first freezer run did not pass"
  assert_logged "tick.start did not report pauseThreshold=98"
}

test_refuses_a_threshold_that_only_begins_with_98() {
  freezer_mode threshold-980
  start
  assert_refused "the first freezer run did not pass"
  assert_logged "tick.start did not report pauseThreshold=98"
}

test_refuses_when_no_threshold_is_reported() {
  freezer_mode no-threshold
  start
  assert_refused "the first freezer run did not pass"
  assert_logged "tick.start did not report pauseThreshold=98"
}

test_stops_t3_when_the_freezer_loop_dies() {
  start
  wait_until_started
  pkill -KILL -P "$entrypoint_pid" -f freezer-loop.sh || fail "the freezer loop was not running"
  wait_for_exit
  [ "$exit_status" -eq 1 ] || fail "exit status $exit_status"
  assert_logged "the freezer loop died"
  assert_t3_gone
}

test_stops_t3_when_ticks_keep_failing() {
  start FREEZER_TICK_SECONDS=1 FREEZER_MAX_TICK_AGE_SECONDS=3
  wait_until_started
  freezer_mode crash
  wait_for_exit
  [ "$exit_status" -eq 1 ] || fail "exit status $exit_status"
  assert_logged "freezer loop giving up"
  assert_t3_gone
}

test_stops_t3_when_the_freezer_stalls() {
  start FREEZER_TICK_SECONDS=1 FREEZER_MAX_TICK_AGE_SECONDS=2 FREEZER_STALL_GRACE_SECONDS=1
  wait_until_started
  pkill -STOP -P "$entrypoint_pid" -f freezer-loop.sh || fail "the freezer loop was not running"
  wait_for_exit
  [ "$exit_status" -eq 1 ] || fail "exit status $exit_status"
  assert_logged "the freezer has stalled"
  assert_t3_gone
}

test_watches_for_new_sessions_only_while_paused() {
  start FREEZER_TICK_SECONDS=1
  wait_until_started
  sleep 1.5
  ! grep -q -- "--hold" "$record/freezer-args" || fail "it held while nothing was paused"
  freezer_mode paused
  for _ in {1..100}; do
    grep -qx -- "--hold=1" "$record/freezer-args" && break
    sleep 0.1
  done
  grep -qx -- "--hold=1" "$record/freezer-args" || fail "it did not watch for new sessions"
  freezer_mode "done"
  for _ in {1..100}; do
    [ ! -e "$sandbox/state/paused" ] && break
    sleep 0.1
  done
  [ ! -e "$sandbox/state/paused" ] || fail "it still counts as paused"
  [ "$(cat "$home"/.phone-outbox/*.txt | cut -d' ' -f1-3 | paste -sd,)" = "🧊 Claude is,▶️ Claude is" ] \
    || fail "the phone was told: $(cat "$home"/.phone-outbox/*.txt)"
}

test_refuses_when_a_claude_cannot_be_paused() {
  freezer_mode pause-failed
  start
  assert_refused "the first freezer run did not pass"
  assert_logged "a running Claude could not be paused"
  [ ! -e "$home/.phone-outbox" ] || fail "the phone was told that Claude is paused: $(cat "$home"/.phone-outbox/*.txt)"
  freezer_mode paused
  start
  wait_until_started
  grep -q "Claude is paused" "$home"/.phone-outbox/*.txt || fail "the phone was not told when pausing worked"
}

test_keeps_the_last_usage_figure_and_the_pause_over_a_restart() {
  mkdir -p "$home/.cache/claude-usage"
  echo '{"data":{"as_of":"2099-01-01T00:00:00Z"}}' >"$home/.cache/claude-usage/plan-limits.json"
  mkdir -p "$sandbox/state"
  echo limit >"$sandbox/state/paused"
  freezer_mode paused
  start
  wait_until_started
  [ -e "$home/.cache/claude-usage/plan-limits.json" ] || fail "the old figure is gone"
  [ "$(cat "$sandbox/state/paused")" = limit ] || fail "it forgot that Claude was paused"
  [ ! -e "$home/.phone-outbox" ] || fail "the phone was told again: $(cat "$home"/.phone-outbox/*.txt)"
}

test_keeps_the_pause_flag_in_the_home_volume() {
  local flag=$home/.cache/ex-longinquo/paused
  mkdir -p "$(dirname "$flag")"
  echo limit >"$flag"
  freezer_mode paused
  start env -u FREEZER_PAUSED_FLAG
  wait_until_started
  [ "$(cat "$flag")" = limit ] || fail "it forgot that Claude was paused"
  [ ! -e "$home/.phone-outbox" ] || fail "the phone was told again: $(cat "$home"/.phone-outbox/*.txt)"
}

test_keeps_the_pause_when_the_freezer_cannot_decide() {
  mkdir -p "$sandbox/state"
  echo limit >"$sandbox/state/paused"
  freezer_mode skipped
  start
  wait_until_started
  [ "$(cat "$sandbox/state/paused")" = limit ] || fail "it forgot that Claude was paused"
  [ ! -e "$home/.phone-outbox" ] || fail "the phone was told: $(cat "$home"/.phone-outbox/*.txt)"
}

test_ends_the_pause_when_the_freezer_releases_claude_without_a_reading() {
  mkdir -p "$sandbox/state"
  echo limit >"$sandbox/state/paused"
  freezer_mode released
  start
  wait_until_started
  [ ! -e "$sandbox/state/paused" ] || fail "it still counts as paused, so Claude can never renew its login"
  grep -q "running again" "$home"/.phone-outbox/*.txt || fail "the phone was not told"
}

test_links_the_phone_alerts() {
  mkdir -p "$home/.t3/userdata/providers/antigravity/abc" "$home/.gemini/config/plugins/mail"
  start
  wait_until_started
  [ "$(readlink "$home/.gemini/config/hooks.json")" = "$root/agents/antigravity-hooks.json" ] || fail "no hooks for the terminal"
  [ "$(readlink "$home/.t3/userdata/providers/antigravity/abc/config/hooks.json")" = "$root/agents/antigravity-hooks.json" ] \
    || fail "no hooks for T3"
  [ -d "$home/.t3/userdata/providers/antigravity/abc/config/plugins/mail" ] || fail "T3 cannot see the plugins"
}

test_refuses_when_the_first_tick_reads_no_usage() {
  freezer_mode no-usage
  start
  assert_refused "the first freezer run did not pass"
  assert_logged "tick.done read no usage figure"
}

test_survives_a_brief_tick_failure() {
  local failed_at
  start FREEZER_TICK_SECONDS=1 FREEZER_MAX_TICK_AGE_SECONDS=60
  wait_until_started
  freezer_mode crash
  for _ in {1..100}; do
    grep -qF "last good freezer tick was" "$sandbox/log" && break
    sleep 0.1
  done
  assert_logged "last good freezer tick was"
  freezer_mode "done"
  failed_at=$(wc -l <"$record/freezer-ticks.jsonl")
  for _ in {1..100}; do
    [ "$(wc -l <"$record/freezer-ticks.jsonl")" -ge $((failed_at + 2)) ] && break
    sleep 0.1
  done
  [ "$(last_tick .mode)" = "done" ] || fail "the freezer did not recover: $(last_tick .mode)"
  kill -0 "$entrypoint_pid" 2>/dev/null || fail "one failed tick stopped the container"
  kill -0 "$(cat "$record/t3-pid")" 2>/dev/null || fail "one failed tick stopped T3"
}

test_keeps_ticking_while_t3_runs() {
  start FREEZER_TICK_SECONDS=1
  wait_until_started
  for _ in {1..100}; do
    if [ "$(wc -l <"$record/freezer-ticks.jsonl")" -ge 3 ]; then
      return
    fi
    sleep 0.1
  done
  fail "fewer than 3 freezer ticks in 10s"
}

test_exits_when_t3_exits() {
  echo 0 >"$record/t3-exit"
  start
  wait_for_exit
  [ "$exit_status" -eq 1 ] || fail "exit status $exit_status"
  assert_logged "T3 exited (status 0)"
}

test_stops_cleanly_when_asked() {
  start
  wait_until_started
  stop
  [ "$exit_status" -eq 143 ] || fail "exit status $exit_status"
  assert_logged "asked to stop"
  assert_t3_gone
}

test_removes_api_keys_and_never_logs_their_values() {
  local name
  local -a names=(ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN ANTHROPIC_BASE_URL AWS_BEARER_TOKEN_BEDROCK CLAUDE_CODE_OAUTH_TOKEN CLAUDE_CODE_USE_BEDROCK GEMINI_API_KEY GOOGLE_API_KEY OPENAI_API_KEY)
  start \
    ANTHROPIC_BASE_URL=stub-value-7 \
    AWS_BEARER_TOKEN_BEDROCK=stub-value-8 \
    CLAUDE_CODE_USE_BEDROCK=stub-value-9 \
    CLAUDE_CODE_OAUTH_TOKEN=stub-value-6 \
    ANTHROPIC_API_KEY=stub-value-1 \
    ANTHROPIC_AUTH_TOKEN=stub-value-2 \
    GEMINI_API_KEY=stub-value-3 \
    GOOGLE_API_KEY=stub-value-4 \
    OPENAI_API_KEY=stub-value-5
  wait_until_started
  assert_logged "API key and provider variables removed: "
  if grep -qF stub-value "$sandbox/log"; then
    fail "a key value was logged"
  fi
  grep -qx HOME "$record/t3-env" || fail "the stub T3 did not record its environment"
  for name in "${names[@]}"; do
    if grep -qx "$name" "$record/t3-env"; then
      fail "T3 was given $name"
    fi
  done
  [ "$(last_tick '.keys | length')" = 0 ] || fail "the freezer was given $(last_tick .keys)"
}

test_logs_when_no_api_keys_are_set() {
  start
  wait_until_started
  assert_logged "API key and provider variables removed: none were set"
}

test_links_the_shared_instructions() {
  start
  wait_until_started
  assert_linked "$home/.claude/CLAUDE.md"
  assert_linked "$home/.gemini/AGENTS.md"
}

test_moves_existing_instructions_aside() {
  local -a aside
  mkdir -p "$home/.claude" "$home/.gemini"
  echo "my own claude notes" >"$home/.claude/CLAUDE.md"
  ln -s /nowhere/else.md "$home/.gemini/AGENTS.md"
  start
  wait_until_started
  assert_linked "$home/.claude/CLAUDE.md"
  assert_linked "$home/.gemini/AGENTS.md"
  aside=("$home"/.claude/CLAUDE.md.before-ex-longinquo.*)
  [ "$(cat "${aside[0]}")" = "my own claude notes" ] || fail "the old CLAUDE.md was not kept"
  assert_logged "moved the existing $home/.claude/CLAUDE.md aside to ${aside[0]}"
  aside=("$home"/.gemini/AGENTS.md.before-ex-longinquo.*)
  [ "$(readlink "${aside[0]}")" = /nowhere/else.md ] || fail "the old AGENTS.md link was not kept"
}

test_leaves_correct_links_alone_on_restart() {
  start
  wait_until_started
  stop
  assert_t3_gone
  rm "$record/t3-pid"
  start
  wait_until_started
  assert_logged "instructions already linked: $home/.claude/CLAUDE.md"
  assert_linked "$home/.claude/CLAUDE.md"
  if compgen -G "$home/.claude/*.before-ex-longinquo.*" >/dev/null; then
    fail "a correct link was moved aside"
  fi
}

run_healthcheck() {
  env -i PATH="$PATH" HOME="$home" FREEZER_HEARTBEAT="$sandbox/state/last-tick" T3_PORT="$1" \
    "$root/container/healthcheck.sh" >"$sandbox/log" 2>&1
}

serve_http() {
  node -e '
    const server = require("node:http").createServer((_, response) => response.end("ok"));
    server.listen(0, "127.0.0.1", () => require("node:fs").writeFileSync(process.argv[1], String(server.address().port)));
  ' "$sandbox/port" &
  server_pid=$!
  for _ in {1..100}; do
    if [ -s "$sandbox/port" ]; then
      return
    fi
    sleep 0.1
  done
  fail "the test web server did not start"
}

test_healthcheck_passes_when_both_are_fine() {
  serve_http
  touch "$sandbox/state/last-tick"
  run_healthcheck "$(cat "$sandbox/port")" || fail "the healthcheck failed"
}

test_healthcheck_fails_without_a_tick() {
  serve_http
  if run_healthcheck "$(cat "$sandbox/port")"; then
    fail "the healthcheck passed"
  fi
  assert_logged "no freezer tick has finished"
}

test_healthcheck_fails_after_three_minutes_without_a_tick() {
  serve_http
  touch --date="181 seconds ago" "$sandbox/state/last-tick"
  if run_healthcheck "$(cat "$sandbox/port")"; then
    fail "the healthcheck passed"
  fi
  assert_logged "the last freezer tick finished"
}

test_healthcheck_fails_when_t3_does_not_answer() {
  touch "$sandbox/state/last-tick"
  if run_healthcheck 1; then
    fail "the healthcheck passed"
  fi
  assert_logged "T3 did not answer on port 1"
}

if [ "$#" -eq 1 ]; then
  set_up
  trap clean_up EXIT
  "$1"
  exit 0
fi

report=${JUNIT_REPORT:-/dev/null}
echo '<testsuite name="startup">' >"$report"
mapfile -t names < <(compgen -A function | grep '^test_')
failed=0
for name in "${names[@]}"; do
  if bash "${BASH_SOURCE[0]}" "$name"; then
    echo "ok   $name"
    echo "<testcase classname=\"startup\" name=\"$name\"/>" >>"$report"
  else
    echo "FAIL $name"
    echo "<testcase classname=\"startup\" name=\"$name\"><failure/></testcase>" >>"$report"
    failed=$((failed + 1))
  fi
done
echo '</testsuite>' >>"$report"
echo "${#names[@]} tests, $failed failed"
[ "${#names[@]}" -gt 0 ] && [ "$failed" -eq 0 ]
