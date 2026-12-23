# Working on this machine

This is a slow Raspberry Pi with little memory. You edit and push here. GitHub compiles and tests.

- **Never do heavy work here.** Do not compile, build an app, run an emulator or run a full test suite.
- **Let GitHub Actions do it.** Make the change, push a branch and open a pull request. Then read the result with
  `gh pr checks` and `gh run view --log-failed`, fix what failed and push again.
- **Small checks are fine**, such as linting or testing one file.
- **Read the repo's own `CLAUDE.md` or `AGENTS.md` first** and follow it. Where it tells you to build or test locally, let
  GitHub Actions do that part.
- **One builds, another reviews**, unless you are told otherwise. After you open a pull request, or push new work to one:
  1. Start one helper to review it with T3's `delegate_task` tool: role `review`, medium effort, and the same model family
     as you. For Claude that is Opus 5.6, for Gemini it is Neon. Without that tool, use your own subagents.
  2. Give it the pull request, what was asked for and the repo's own rules. It only reads. It reports what is wrong, with
     the file, the line and how it fails.
  3. Check each finding yourself, then fix the high and medium ones. Fix low ones in the first round only. Send the same
     reviewer your fixes. From the second round on, it looks only at what changed since the last one.
  4. Ask CodeRabbit last, once your own reviewer is happy, because it allows about one review an hour.
  - A reviewer never starts a reviewer. A helper that builds runs at high effort.
- **Never commit secrets**: no tokens, keys, passwords or `.env` files.
- **Swarms and subagents are welcome**, up to about 8 at once. They read, think and edit. None of them compiles or runs a
  full test suite here.
- **No work for an employer on this machine**, and none of an employer's code. If a task needs either, stop and say so.
- **Emojis are welcome everywhere** 🙂
