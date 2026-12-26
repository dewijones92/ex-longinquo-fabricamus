# 3. The shared browser keeps its sandbox, and the Pi gets a newer kernel first 🌐

Status: proposed, 2026-12-26. The part in this repository is safe to merge as it is. The part on the Pi waits for the owner.

## Context

T3 has a browser that the owner and the agents share. It needs libraries that the image did not have, and it needs Chrome's sandbox. T3
starts Chrome with the sandbox on, and does not start it at all where the sandbox cannot work.

The sandbox is the wall between a web page and the rest of the container. Here it matters more than usual: the container holds the
logins for GitHub, Claude and Google, and the browser holds whatever the owner signs in to. Chrome builds that wall from user namespaces,
which Docker's seccomp filter refuses to a container without privileges.

Allowing them has a price of its own. In a namespace of its own, any program in the container can reach parts of the kernel that
normally only root can. The Pi's kernel was 6.1.21, from April 2023. A public program turns
[CVE-2024-1086](https://security-tracker.debian.org/tracker/CVE-2024-1086) into root on such kernels.
[It needs](https://github.com/Notselwyn/CVE-2024-1086) user namespaces and `nf_tables`, which Docker's network rules on the Pi use. The fix is
in 6.1.76. Its author tested it on x64 only, but the mistake itself is not tied to a processor. An agent that is tricked into running such a
program would have the whole Pi, without a code for [the door](0002-a-door-to-the-pi.md).

## Decision

- Chrome keeps its sandbox. `T3CODE_SERVER_BROWSER_SANDBOX=0` is not set.
- `host/chrome-seccomp.json` is Docker's own filter with three calls added:
  - `clone` with new user, PID and network namespaces. New mount, cgroup, UTS and IPC namespaces stay refused.
  - `unshare` for a user namespace alone.
  - `chroot`, with which Chrome takes the files away from a page. The kernel allows it only inside such a namespace.
- The Pi gets a kernel with its security fixes before it gets that filter, never the other way round.
- The filter lives here, where CI runs the browser under it. It reaches the Pi by hand, as [ADR 1](0001-the-pi-side-is-applied-by-hand.md) says.
- A browser that cannot start never stops T3.

## What else was possible

| Choice | Why not |
|---|---|
| No sandbox | One hole in Chrome, and the page a tab shows can read every login in the container. T3 pins Chrome's version, so known holes stay open until T3 updates |
| `seccomp=unconfined` | Works, but removes the filter from every agent, for all calls and not three |
| `--privileged` | Every agent would be as good as root on the Pi |
| The old kernel with the filter | Chrome is safer, the Pi is not: see above |
| No shared browser | The safest. The owner then does the clicking alone |

## Consequences

- Each of the three calls is needed. [CI tried the filter](https://github.com/dewijones92/ex-longinquo-fabricamus/actions/runs/51970130693)
  without each one, on arm64, and Chrome did not run. Under Docker's own filter it stops with "No usable sandbox".
- The added calls are open to every program in the container, not only to Chrome, because the filter belongs to the container. A kernel
  that is kept up to date is the price of this browser from now on. The next hole of this kind will come.
- The filter is a copy of Docker's from [moby/profiles](https://github.com/moby/profiles) `seccomp/v0.3.0`, the one in Docker 29.10. It
  does not follow Docker's updates. After a big Docker update on the Pi, copy the new one, add the three rules and update the hash in
  `tests/chrome-seccomp.test.mjs`.
- CI's Docker is not the Pi's: it has a newer kernel and AppArmor, and the Pi has neither. So CI proves that the filter is enough for
  Chrome, not that the Pi's kernel is safe.
- Memory, measured in the same run on top of what was in use: 225 MB with a GitHub page open, 340 MB with three pages, and 45 MB after the
  last one closed. T3 closes an agent's hidden tab after 30 minutes without use, but keeps the browser
  with the saved sign-ins until T3 stops. The one for incognito tabs goes after 5 minutes without a tab. When memory
  runs out, the pages go before T3 does.
- Every agent in the container can read the saved sign-ins. The sandbox does not change that. The README says so.
- The image grows by the fonts, 102 MB, of which 89 MB is Chinese, and by the libraries.
