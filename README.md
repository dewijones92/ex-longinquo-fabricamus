# ex-longinquo-fabricamus

"We build from afar." One container for the Raspberry Pi that holds [T3 Code](https://github.com/pingdotgg/t3code),
Claude Code and Antigravity. T3 Code is the web page. Whoever opens it can run commands, so it belongs behind an owner-only
login (below, `https://t3.example.com`). The Pi is slow, so agents there edit and push, and GitHub Actions builds and
tests. 🥧

A usage freezer pauses every Claude session at 98% of any plan limit, to keep it off paid credits. T3 never runs without
it. The freezer cannot stop a request that has already gone, so switch extra usage off on the account if you can. 🧊

## How it starts

`container/entrypoint.sh` runs under tini as `dewi` (1000:1000) and does this in order:

1. Removes every variable that could make an agent use a paid key or another provider (`ANTHROPIC_*`, `AWS_*`,
   `CLAUDE_CODE_USE_*`, `GEMINI_*`, `GOOGLE_*`, `OPENAI_*` and `CLAUDE_CODE_OAUTH_TOKEN`), and logs which were set, never
   their values. A project's own settings file cannot bring a paid key back: `agents/claude-managed-settings.json` allows
   only the Claude subscription login. The same file stops Claude from downloading the account's own skills and plugins, so a
   team's material does not end up here. To block a connector as well, list it under `deniedMcpServers` in
   `~/.claude/settings.json`, which stays on the volume.
2. Checks that the freezer is there. It is [claude-tools](https://github.com/dewijones92/claude-tools), built into the image
   at the commit in `CLAUDE_TOOLS_SHA` and owned by root, so agents in the container cannot change it.
3. Links `~/.claude/CLAUDE.md` and `~/.gemini/AGENTS.md` to the shared instructions in `agents/AGENTS.md`. A file already
   there is moved to `<name>.before-ex-longinquo.<time>`.
4. Links the phone alerts and the terminal's plugins into each of T3's Antigravity folders. T3 keeps those apart from
   `~/.gemini`. A new Antigravity provider gets them at the next start.
5. Runs the freezer once, then starts the freezer loop and T3 on port 3773. A pause carries on over a restart.

The loop runs the freezer every 60 seconds. While Claude is paused it also looks five times a second for new sessions and
pauses them. With no Claude subscription signed in, every session is paused, because it could only be using a paid key. T3's own check on
Claude is paused too, so T3 may say Claude is not responding until the pause ends.

T3 does not start if the freezer is missing, or if its first run fails, logs neither `tick.done` nor
`tick.skipped`, reads no usage figure, leaves a Claude running that it should have paused, or does not report
`pauseThreshold=98`. The log line begins `REFUSING TO START T3`.

The container exits, so that Docker restarts it, if T3 exits, if the freezer loop dies, or if there has been no good
freezer run for a little over 3 minutes, whatever the reason. The healthcheck passes when T3 answers and the last good
freezer run is under 3 minutes old.

## Phone alerts 📱

`container/tell-phone.mjs` is a hook in both agents. It leaves a one-line message in `~/.phone-outbox` when a turn that took
over a minute finishes (✅) or fails (❌), and when Claude needs an answer (🙋). The freezer leaves one when it pauses Claude
(🧊) and when Claude runs again (▶️). Swarm helpers stay quiet; only the thread that started them reports.

Nothing here sends them. The host watches the folder and runs `container/drain-phone-outbox.mjs`, which prints a file name, a
tab and a message on each line. Once a message has gone, the host runs it again with `--sent` and that file name. So a
message waits until it is sent, and the container holds no login for a chat service.

## No builds here 🚫

`container/no-builds.mjs` is a hook in both agents. Before each command it refuses the usual build, test and lint tools
(Gradle, npm, pnpm, Vitest, ESLint, pytest, Flutter, make and so on) and tells the agent to push and let GitHub Actions do
it. Updating only a lockfile is allowed. It stops habits, not an agent that hides a build inside a script of its own.

## Working on the Pi itself 🔐

The container cannot touch the Pi around it, except through a door that opens with a code from the owner's authenticator app.

- `on-pi '<command>'` runs a command on the Pi. While the door is shut it does nothing and tells the agent what to ask for.
- `unlock-pi`, typed by the owner in T3's terminal, asks for the 6 digits and opens the door for an hour, for every agent in the
  container. `unlock-pi --lock` shuts it sooner, and so does a restart of the Pi.

The door is `host/pi-door.py`, on the Pi. The container's key can start only that script, so the container never sees the secret behind
the codes, and nothing in the container decides whether the door is open. A code works once. After five wrong ones in a row no code works
for 15 minutes, then 30, and so on up to a day. The owner's phone hears about every opening. Each command is in the Pi's journal:
`journalctl -t pi-door`.

To set it up, on the Pi:

1. Copy `host/pi-door.py` to `/usr/local/bin/pi-door`, owned by root. After a change to it here, copy it again: no deploy does that.
2. Run `pi-door setup` and add the address it prints to an authenticator app, as a QR code or by its secret. Keep the secret in a
   password manager as well, for a lost phone. `pi-door setup --replace` makes a new one and stops the old one.
3. Type `unlock-pi` in T3. It makes the container's key and prints the line for `~/.ssh/authorized_keys` on the Pi. To hear about each
   opening, put `PI_DOOR_NOTIFY=<a program that takes a message>` in front of the command in that line.

To take the access away, delete that line. What this does not protect against: [ADR 2](docs/adr/0002-a-door-to-the-pi.md).

## The shared browser 🌐

T3's built-in browser runs in the container and shows its page in T3. The owner can sign in to a website there, and an agent can then
click for them. The image holds the libraries and the fonts, Chinese and emoji included. T3 downloads the browser itself the first time,
to `~/.t3/tools`. It needs one file on the Pi, `host/chrome-seccomp.json`, and a kernel with its security fixes, for the reasons in
[ADR 3](docs/adr/0003-the-shared-browser-keeps-its-sandbox.md). Without them only the browser fails. T3 runs on.

**Every agent in the container can use what you sign in to there.** They run as the same user as the browser, so any of them can open
the same pages, and can read the saved sign-ins in `~/.t3/userdata/server-browser/profiles`. Sign in only to what you would trust all of
them with, and not to your bank or your main mailbox. The sign-ins stay on the volume, through deploys and into its backups.

- **To sign out:** use the website's own sign-out. That also ends a session that somebody copied.
- **To leave nothing behind:** open the page in T3's Incognito profile. Any other tab, an agent's too, carries the saved sign-ins.
- **To wipe every sign-in:** close the browser's tabs, then run
  `docker exec ex-longinquo-fabricamus sh -c 'pkill -x chrome-headless; sleep 3; rm -rf ~/.t3/userdata/server-browser/profiles'`.
  This wipes the Pi's copy only, so sign out on the website first.

## What the Pi must provide

The compose module and the deploy script live in the Pi's dot-files, and are
[applied by hand on purpose](docs/adr/0001-the-pi-side-is-applied-by-hand.md). They need:

| What | Why |
|---|---|
| A volume at `/home/dewi`, owned by 1000:1000 | Logins, threads, projects and the freezer's cache survive a new container |
| `restart: unless-stopped` | The container stops itself when the freezer breaks |
| Its own cgroup namespace (the Docker default) | Without it the freezer pauses nothing, so T3 refuses to start |
| IPv6 sockets left enabled | T3's source says Antigravity needs them |
| A proxy in front that passes on only T3's own cookie (`t3_session…`) | Agents run as the same user as T3, so they could read any other cookie it is sent |
| `host/chrome-seccomp.json` as the container's seccomp profile, on a kernel of at least 6.1.76 and better the newest | Chrome's sandbox, see [the shared browser](#the-shared-browser-). Put the kernel first |
| A memory limit of 3 GB | T3 and eight agents take about 1.7 GB, and the browser 0.2 to 0.4 GB while it is used |
| `host/pi-door.py` and the public half of the container's key, if agents may work on the Pi | `on-pi`, see above |
| A forced-command SSH key that accepts `deploy sha256:<digest> <commit>` | The deploy job. Registry user and token arrive on stdin |

The examples below assume the container is called `ex-longinquo-fabricamus`.

## Signing in

1. **T3.** Run `docker exec -it ex-longinquo-fabricamus t3 pair`. The link it prints holds a container address, so
   replace the part before `/pair` with `https://t3.example.com`. It lasts 5 minutes.
2. **Claude.** In T3, open Settings, Providers, Claude Code and sign in with the Claude subscription. Or run
   `docker exec -it ex-longinquo-fabricamus claude auth login`. Do not type `/login` in a session: until you are signed in,
   sessions are paused.
3. **Antigravity.** In T3, open Settings, Providers, Antigravity, turn it on, sign in with Google and paste the code back.
   T3 keeps its own Antigravity login. To use `agy` in a terminal as well, run
   `docker exec -it ex-longinquo-fabricamus agy` and sign in there too.
4. **GitHub.** Run `docker exec -it ex-longinquo-fabricamus gh auth login`, then
   `docker exec ex-longinquo-fabricamus gh auth setup-git`, so that agents can push and open pull requests.

Use one Claude account, in the default `~/.claude`. The freezer reads its usage from the login there, so it cannot see the
limits of a second account, or of a token or API key typed into T3's settings. Never put a key in the compose file either:
it is removed for T3, but `docker exec` would still see it.

## Updating

[Renovate](renovate.json) opens the pull requests at weekends, once a release is 3 days old. CI builds the image and
starts it on amd64 and arm64. Patch, minor and base image digest updates then merge by themselves. Majors, and minor versions of T3 while it
is at 0.x, wait for a person. A merge to `main` publishes the image and, when the repository variable `DEPLOY_ENABLED` is `true`, deploys it.

- **By hand:** change the version in the `Dockerfile` and open a pull request. Antigravity has a version and a SHA-256
  for each architecture, and all four must change together.
- **The freezer:** push to `main` in claude-tools. Renovate moves the pin here without waiting for the weekend.
- Nothing updates itself inside the container. The programs are owned by root and their updaters are switched off.
- A deploy replaces the container, which interrupts any agent that is working.

Secrets for the deploy job, in the environment `pi`, which only `main` can use: `PI_DEPLOY_SSH_KEY`, `PI_HOST`,
`PI_KNOWN_HOSTS`.

## Changing this repo 🔍

Every change is a pull request, and merges only when every check is green. `review-pr <number>` gets it reviewed by a
separate agent, and the [shared rules](https://github.com/dewijones92/semel-scriptum-ubique-valet) decide what must be dealt
with. The container has that command. It fetches the shared rules each time, so a new rule needs no new image.

A pull request also claims what is true now, under `📸 Evidence` in its description, and
[CI proves it](https://github.com/dewijones92/semel-scriptum-ubique-valet#evidence-that-it-works-). Here a claim names a test: either
a Node test, such as `(test "a code works once")`, or a startup test, such as `(test "test_refuses_without_the_freezer")`.

## Getting back in when it breaks

- **Why did it stop?** `docker logs --tail 100 ex-longinquo-fabricamus`. Look for `REFUSING TO START T3`. Keep these logs
  private: T3 prints a pairing link at every start, and the freezer names the sessions it pauses.
- **Is it healthy?** `docker exec ex-longinquo-fabricamus /opt/ex-longinquo/bin/healthcheck.sh`
- **Is Claude paused, and why?** `docker exec ex-longinquo-fabricamus /opt/ex-longinquo/bin/freezer.sh --status`
- **T3 asks to pair again:** run `t3 pair` as above.
- **It keeps restarting and you need a shell:** start the image with
  `docker run --rm -it --entrypoint bash` and the same volumes. The freezer is not running in that shell, so do not start
  Claude there.
- **A bad release:** deploy the previous digest again with the Pi's deploy script. Published images are tagged
  `sha-<commit>` and `v0.1.<run>`.

## Checks

| Command | What it proves |
|---|---|
| `node --test tests/*.test.mjs` | Renovate can read every pin, the phone alerts say the right thing, builds are refused while editing, reading and Git are not, and the door to the Pi opens only with a code, for an hour |
| `tests/entrypoint.test.sh` | Each refusal, the removal of paid keys, the links, a stalled freezer and the shutdown, against a stub freezer and a stub T3 |
| `tests/image.test.sh IMAGE` | The built image starts the real T3, and the real freezer pauses the real Claude at 98%, and a new one too, and lets it carry on (made-up usage, no network). `review-pr` can fetch the shared rules (with network). T3's own browser opens a page inside Chrome's sandbox, and a sign-in is still there in a new container (with network). The filter for that is held to Docker's own plus three calls by `tests/chrome-seccomp.test.mjs` |

CI also runs shellcheck, hadolint and actionlint.
