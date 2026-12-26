#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
image=${1:?usage: tests/image.test.sh IMAGE}
name=ex-longinquo-test-$$
browser=ex-longinquo-browser-$$

clean_up() {
  docker rm --force "$name" "$browser" >/dev/null 2>&1 || true
  docker volume rm "$browser" >/dev/null 2>&1 || true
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

start_browser_container() {
  docker run --detach --name "$browser" --hostname ex-longinquo --volume "$browser:/home/dewi" \
    --cap-drop ALL --security-opt no-new-privileges \
    --security-opt "seccomp=$root/host/chrome-seccomp.json" "$image" >/dev/null
}

docker run --detach --name "$name" --network none "$image" >/dev/null
start_browser_container

wait_until_healthy() {
  local health=starting
  for _ in {1..60}; do
    health=$(docker inspect --format '{{.State.Status}}/{{.State.Health.Status}}' "$1")
    [ "$health" != running/starting ] && break
    sleep 3
  done
  [ "$health" = running/healthy ] || fail "the container $1 is $health"
}
wait_until_healthy "$name"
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
echo "ok   the Pi is locked until a person unlocks it"

in_browser_container() {
  docker exec "$browser" "$@"
}

browser_fail() {
  docker logs "$browser" 2>&1 | grep -iE 'browser|preview|sandbox' | tail -n 40 || true
  in_browser_container ps -eo pid,stat,args | cut -c 1-200 || true
  fail "$*"
}

open_page() {
  local expected_cookie=$1
  local seen=
  docker exec --interactive "$browser" sh -c 'mkdir -p /tmp/page && cat >/tmp/page/index.html' <"$root/tests/browser-page.html"
  in_browser_container pkill --full 'http.server 8000' && sleep 1
  docker exec --detach "$browser" sh -c \
    'exec python3 -u -m http.server 8000 --bind 127.0.0.1 --directory /tmp/page >/tmp/page.log 2>&1'
  docker exec --env T3CODE_THREAD_ID=image-test "$browser" t3 browser open http://127.0.0.1:8000/ \
    || browser_fail "T3 did not take the page"
  for _ in {1..90}; do
    seen=$(in_browser_container sed -n 's/.*GET \/seen?\([^ ]*\) .*/\1/p' /tmp/page.log | head -n 1)
    [ -n "$seen" ] && break
    sleep 1
  done
  [ "$seen" = "latin=drawn&chinese=drawn&emoji=drawn&cookie=$expected_cookie" ] \
    || browser_fail "the page reported \"${seen:-nothing}\", expected cookie $expected_cookie"
}

wait_until_healthy "$browser"
open_page none
echo "ok   T3's own browser opens a page, runs its script and draws Latin, Chinese and emoji"

renderer=$(in_browser_container pgrep --full -- '--type=renderer' | head -n 1) || browser_fail "the page has no process"
if in_browser_container pgrep --full --list-full -- 'chrome-headless-shell.*--no-sandbox'; then
  browser_fail "the browser runs without its sandbox"
fi
sandboxed=$(in_browser_container cat "/proc/$renderer/status" \
  | awk '/^NSpid:/ { ids = NF - 1 } /^Seccomp_filters:/ { filters = $2 } END { print ids, filters }')
read -r pid_namespaces filters <<<"$sandboxed"
[ "$pid_namespaces" -ge 2 ] || browser_fail "the page shares the container's processes"
[ "$filters" -ge 2 ] || browser_fail "the page has only the container's filter"
echo "ok   the page is inside Chrome's own sandbox"

t3_pid=$(in_browser_container pgrep --exact t3 | head -n 1)
t3_score=$(in_browser_container cat "/proc/$t3_pid/oom_score_adj")
page_score=$(in_browser_container cat "/proc/$renderer/oom_score_adj")
[ "$page_score" -gt "$t3_score" ] || browser_fail "short of memory, T3 ($t3_score) would go before the page ($page_score)"
echo "ok   when memory runs out, the page ($page_score) goes before T3 ($t3_score)"

docker stop "$browser" >/dev/null
docker rm "$browser" >/dev/null
start_browser_container
wait_until_healthy "$browser"
open_page signed%3Din
echo "ok   a sign-in is still there in a new container"

wipe=$(sed -n "s/.*\`docker exec ex-longinquo-fabricamus sh -c '\(.*server-browser\/profiles\)'\`.*/\1/p" "$root/README.md")
[ -n "$wipe" ] || fail "the README no longer says how to wipe the sign-ins"
in_browser_container sh -c "$wipe" || browser_fail "the README's command to wipe the sign-ins failed"
open_page none
echo "ok   the README's command wipes the sign-ins, and the browser starts again"

in_browser_container tar -C /home/dewi/.t3 -c tools | docker exec --interactive "$name" tar -C /home/dewi/.t3 -x
docker exec --env T3CODE_THREAD_ID=image-test "$name" t3 browser open http://127.0.0.1:3773/ \
  || fail "T3 did not take the page"
blocked=
for _ in {1..30}; do
  blocked=$(docker logs "$name" 2>&1 | grep -F "This host blocks the sandbox T3's browser runs in (") && break
  sleep 1
done
[ -n "$blocked" ] || fail "T3 did not say that Docker's own filter blocks its browser"
if inside pgrep --full -- '--type=renderer'; then
  fail "the browser opened a page under Docker's own filter"
fi
inside /opt/ex-longinquo/bin/healthcheck.sh || fail "T3 is not healthy after its browser failed to start"
echo "ok   under Docker's own filter T3 cannot start its browser, says so, and stays healthy"
