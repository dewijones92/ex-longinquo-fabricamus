# ex-longinquo-fabricamus

A container image with T3 Code, Claude Code and Antigravity for a Raspberry Pi. Read `README.md` first.

`agents/AGENTS.md` is not about this repo. It is the instructions file that agents inside the container read.

## Rules

- **T3 must never run without a working freezer.** Any new failure in `container/` has to stop T3, not be skipped. Add a
  test for it in `tests/entrypoint.test.sh`.
- **The freezer lives in `dewijones92/claude-tools`, and only there.** Change it there, never copy it here. The startup tests
  use the stub in `tests/stubs/freezer`; the image test uses the real one.
- **`claude` must stay a real file at `/usr/local/bin/claude`.** The freezer finds Claude by the name `claude` or
  `claude.exe`, of the process or of the program it runs. Another name would never be paused.
- **This repository is public, and so are its build logs.** Nothing private and no names of employers or customers, in files,
  commits, pull requests or test output.
- **Everything the container needs from outside is in the README's table.** The host's side lives elsewhere,
  and is [applied by hand on purpose](docs/adr/0001-the-pi-side-is-applied-by-hand.md).
- **Every version pin needs a Renovate manager.** `tests/pins.test.mjs` fails if one is missing.
- **Antigravity has a version for each architecture on purpose.** Renovate updates a version and its checksum as one
  piece of text, so a shared version line would leave the second checksum stale.
- **Pull requests build and start the image.** Renovate merges on green, so do not limit that job to `main`.
- No code comments. Explain why in the commit message.
- Emojis are welcome everywhere 🙂
- Never log the value of a key or token.

## Checks

`node --test tests/*.test.mjs` and `tests/entrypoint.test.sh` need Node 24, jq, curl and pkill.
`tests/image.test.sh IMAGE` needs Docker and a built image.
