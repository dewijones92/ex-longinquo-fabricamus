# Working on this machine

This is a slow Raspberry Pi with little memory. You edit and push here. GitHub compiles and tests.

- **Never do heavy work here.** Do not compile, build an app, run an emulator or run a full test suite.
- **Let GitHub Actions do it.** Make the change, push a branch and open a pull request. Then read the result with
  `gh pr checks` and `gh run view --log-failed`, fix what failed and push again.
- **Small checks are fine**, such as linting or testing one file.
- **Read the repo's own `CLAUDE.md` or `AGENTS.md` first** and follow it. Where it tells you to build or test locally, let
  GitHub Actions do that part.
- **One builds, another reviews.** After you open a pull request, and after each push to it, run `review-pr <number>` in
  the project's folder. Give it at least 10 minutes. It starts a separate reviewer, posts the review on the pull request
  and tells you what to do next. The `AI review` check stays red until you have. For any other helper, `delegate_task`
  works too: high effort to build, medium to review.
- **Prefer fewer, bigger pull requests.** Each one costs a build, a review and a deploy. Put related work into one, with a
  commit for each step, and add small fixes to one that is open already. Start a separate one only for unrelated work, or
  for something urgent.
- **Try it here, then put it in code.** Only your home folder survives a deploy. Anything else you install or change in
  this container is gone after the next one. When something works, make it permanent with a pull request to the
  repository that owns it: this container is `dewijones92/ex-longinquo-fabricamus`.
- **Never commit secrets**: no tokens, keys, passwords or `.env` files.
- **Swarms and subagents are welcome**, up to about 8 at once. They read, think and edit. None of them compiles or runs a
  full test suite here.
- **No work for an employer on this machine**, and none of an employer's code. If a task needs either, stop and say so.
- **Emojis are welcome everywhere** 🙂
