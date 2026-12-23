# 1. The Pi's own files are kept in code, but applied by hand 🔒

Status: accepted, 2026-12-23. [ADR 2](0002-a-locked-key-to-the-pi.md) adds a way for the owner to let an agent in the container apply them.

## Context

Everything inside the container reaches the Pi by itself: a pull request, green checks, a merge, a new image, a deploy. A few
files live outside it, on the Pi: the compose file, the deploy script, the web address in front of T3, the sender of the phone
alerts and the backup.

Deploying those from here too would be simpler. But the agents in the container can push and merge on GitHub. Whatever this
repository can change on the Pi, a tricked or mistaken agent can change too.

## Decision

- A deploy can do one thing on the Pi: run an image of this repository, named by its digest. The SSH key accepts nothing else.
- The Pi's own files are kept in its dot-files repository, which the container has no key for. The owner, or an agent that
  works for them outside the container, applies them by hand.
- Trying something out by hand is fine. It is done when it is in one of the two repositories.

## Consequences

- An agent in the container cannot take over the Pi through a merge. The worst it can ship is a bad container.
- A change that needs both sides takes two steps, in an order that the pull request has to name.
- The Pi's own files can drift from their repository. They rarely change, so that is a fair price.
