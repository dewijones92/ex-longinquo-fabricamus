#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
image=${1:?usage: tests/image.test.sh IMAGE}
name=ex-longinquo-test-$$

clean_up() {
  docker rm --force "$name" >/dev/null 2>&1 || true
}
trap clean_up EXIT

fail() {
  echo "FAILED: $*"
  docker logs "$name" 2>&1 | tail -n 80 || true
  docker inspect --format '{{json .State}}' "$name" || true
  exit 1
}

pin() {
  sed -n "s/^ARG $1=//p" "$root/Dockerfile"
}

inside() {
  docker exec "$name" "$@"
}

assert_version() {
  local expected=$1
  local actual
  shift
  actual=$(inside "$@" 2>&1) || fail "$* exited with an error: $actual"
  [[ " ${actual//$'\n'/ } " == *[\ v]"$expected"\ * ]] || fail "$* says \"$actual\", expected $expected"
  echo "ok   $1 is $expected"
}

if refused=$(docker run --rm --tmpfs /opt/claude-tools "$image" 2>&1); then
  fail "the image started without the freezer"
fi
[[ "$refused" == *"REFUSING TO START T3: there is no freezer"* ]] || fail "unexpected refusal: $refused"
echo "ok   refuses to start without the freezer"

if refused=$(docker run --rm --cgroupns host "$image" 2>&1); then
  fail "the image started where the freezer cannot pause anything"
fi
[[ "$refused" == *"REFUSING TO START T3: the container needs its own cgroup namespace"* ]] \
  || fail "unexpected refusal: $refused"
echo "ok   refuses to start in the host's cgroup namespace"

docker run --detach --name "$name" --network none "$image" >/dev/null

health=starting
for _ in {1..60}; do
  health=$(docker inspect --format '{{.State.Status}}/{{.State.Health.Status}}' "$name")
  [ "$health" != running/starting ] && break
  sleep 3
done
[ "$health" = running/healthy ] || fail "the container is $health"
echo "ok   real T3 starts and the container is healthy"

[ "$(inside id -u):$(inside id -g):$(inside id -un)" = 1000:1000:dewi ] || fail "runs as $(inside id)"
echo "ok   runs as dewi, 1000:1000"

if inside sh -c 'echo x >> /opt/claude-tools/claude-usage-monitor.ts' 2>/dev/null; then
  fail "agents can change the freezer"
fi
echo "ok   agents cannot change the freezer"

[ "$(inside cat /opt/claude-tools/VERSION)" = "$(pin CLAUDE_TOOLS_SHA)" ] || fail "the freezer is another version"
assert_version "$(pin T3CODE_VERSION)" t3 --version
assert_version "$(pin CLAUDE_CODE_VERSION)" claude --version
assert_version "$(pin AGY_X64_VERSION)" agy --version

docker exec --detach "$name" sh -c \
  'sleep 120 | claude --print --verbose --input-format stream-json --output-format stream-json >/tmp/claude.log 2>&1'
sleep 5
claude_pid=$(inside ps -C claude -o pid=,args= | awk '/ --print / { print $1 }')
[[ "$claude_pid" =~ ^[0-9]+$ ]] \
  || fail "a running claude has another process name, so the freezer could not see it: $(inside ps -eo comm=,args=)"
[ "$(inside readlink "/proc/$claude_pid/exe")" = /usr/local/bin/claude ] \
  || fail "claude runs as $(inside readlink "/proc/$claude_pid/exe"), so pausing it might not stop the real program"

expect_at() {
  local percent=$1
  local kind=$2
  local age_minutes=$3
  local want=$4
  local when="with $kind at $percent%, read $age_minutes minutes ago"
  local state t3_state
  docker exec --interactive "$name" node --input-type=module - "$percent" "$kind" "$age_minutes" \
    <"$root/tests/usage-fixture.mjs"
  inside /opt/ex-longinquo/bin/freezer-tick.sh >/dev/null 2>&1 || fail "the freezer run failed $when"
  state=$(inside ps -o stat= -p "$claude_pid") || fail "claude had gone $when"
  case "$state" in
    T*) state=paused ;;
    Z*) fail "claude died $when" ;;
    *) state=running ;;
  esac
  [ "$state" = "$want" ] || fail "claude was $state $when, expected $want"
  t3_state=$(inside ps -o stat= -C t3 | head -n 1)
  [[ "$t3_state" != T* ]] || fail "T3 was paused too"
  echo "ok   the real claude is $want $when"
}
expect_new_claude_paused() {
  local pid state=
  inside cp /usr/local/bin/claude /tmp/claude.exe
  docker exec --detach "$name" /opt/ex-longinquo/bin/freezer.sh --hold=30
  docker exec --detach "$name" sh -c 'cd /tmp && sleep 120 | /tmp/claude.exe --print x'
  for _ in {1..15}; do
    pid=$(inside pgrep --exact claude.exe | head -n 1) && state=$(inside ps -o stat= -p "$pid") || state=
    [[ "$state" == T* ]] && break
    sleep 1
  done
  [[ "$state" == T* ]] || fail "a claude.exe started during a pause was not paused within 15s: ${state:-gone}"
  inside kill -KILL "$pid"
  echo "ok   a claude.exe started during a pause is paused too"
}
expect_at 97 session 0 running
expect_at 98 session 0 paused
expect_new_claude_paused
expect_at 5 session 0 running
expect_at 98 weekly_all 0 paused
expect_at 5 weekly_all 0 running
expect_at 5 session 20 paused
expect_at 5 session 0 running

for tool in git gh ssh rg jq curl ps tini less python3 pip3 pdftotext unzip file sqlite3; do
  inside sh -c "command -v $tool" >/dev/null || fail "$tool is missing"
done
echo "ok   all tools are present"

for link in /home/dewi/.claude/CLAUDE.md /home/dewi/.gemini/AGENTS.md; do
  inside grep -q "slow Raspberry Pi" "$link" || fail "$link does not lead to the shared instructions"
done
echo "ok   both agents read the shared instructions"
usage=$(docker run --rm --entrypoint review-pr "$image" 2>&1) || true
[[ "$usage" == *"usage: review-pr <number>"* ]] || fail "review-pr does not start: $usage"
echo "ok   review-pr fetches the shared rules and starts"
locked=$(inside on-pi hostname 2>&1) && fail "on-pi ran while the Pi was locked"
[[ "$locked" == *"type: unlock-pi"* ]] || fail "on-pi does not say how to unlock the Pi: $locked"
refused=$(inside unlock-pi 2>&1) && fail "unlock-pi ran without a terminal"
[[ "$refused" == *"needs a person"* ]] || fail "unlock-pi does not start: $refused"
locked=$(inside totum-audio Haf69Fjzq4I 2>&1) && fail "totum-audio ran while the Pi was locked"
[[ "$locked" == *"type: unlock-pi"* ]] || fail "totum-audio does not say how to unlock the Pi: $locked"
echo "ok   the Pi is locked until a person unlocks it"
