# 2. Agents reach the Pi with a key that only the owner can unlock 🔐

Status: accepted, 2026-12-23. Adds to [ADR 1](0001-the-pi-side-is-applied-by-hand.md).

## Context

The owner will be away for weeks with only a phone. Some jobs end with a step on the Pi itself, such as linking two containers or
changing the web server. ADR 1 leaves those to an agent outside the container, and there will not be one.

A key that always works would solve that. But every agent here could use it at any time, and they read web pages, emails and reports that
strangers can write. One that is tricked would have the whole Pi, not only this container.

## Decision

- The container gets a key to the Pi, scrambled with a password that only the owner knows.
- The owner types the password in T3's terminal. `ssh-agent` then holds the key in memory for an hour and forgets it.
- The Pi accepts the key only from the container's network, so a stolen copy is of no use elsewhere.
- Agents ask, say why, and show a change before they make it.

## Consequences

- Nothing can happen on the Pi without the owner first typing a password. The deploy key stays as narrow as it was.
- In that hour every agent in the container can use the key, with everything the Pi's user may do. An agent that is tricked just then could
  also leave itself another way in.
- Agents run as the same user as the terminal, so one that is already turned could wait for the password. The lock guards against
  mistakes and passing tricks, not against that.
- It does not help when T3 is down. The owner needs a second way in for that, such as an SSH app on the phone.
