# 2. Agents reach the Pi through a door that only the owner can open 🔐

Status: accepted, 2026-12-23. Adds to [ADR 1](0001-the-pi-side-is-applied-by-hand.md). It replaces a key locked with a password, which
was built the same evening and never used. Changed 2026-12-29: a code opens the door for 24 hours instead of one.

## Context

The owner will be away for weeks with only a phone. Some jobs end with a step on the Pi itself, such as linking two containers or
changing the web server. ADR 1 leaves those to an agent outside the container, and there will not be one.

A key that always works would solve that. But every agent here could use it at any time, and they read web pages, emails and reports that
strangers can write. One that is tricked would have the whole Pi, not only this container.

A key locked with a password is better, but a long password is hard to type on a phone, and whoever sees it once has it for good.

## Decision

- The container's key can start one script on the Pi, `pi-door`, and nothing else, and only from the container's network.
- The script runs a command only while the door is open. A 6-digit code from the owner's authenticator app opens it for 24 hours.
  It was one hour at first. The owner found a code for every hour of work too much on a phone, and chose a day.
- The Pi checks the code and holds the secret behind it. Nothing in the container can, because every agent there runs as the same user.
- A code works once, and wrong ones make the door stay shut for longer and longer.
- The Pi itself tells the owner's phone about each opening, so no agent can hold that back.
- The script lives here, where it is tested and reviewed together with the container's half. It reaches the Pi by hand, as ADR 1 says.

## Consequences

- Nothing can happen on the Pi without a code first. The deploy key stays as narrow as it was.
- In that day every agent in the container can run anything that the Pi's user may, which includes leaving another way in. The alert and
  the journal show that something happened, not that it was harmless.
- A day is a long time for an agent that is tricked: `unlock-pi --lock` shuts the door when the work is done.
- A command that started within the day runs to its end.
- An agent that keeps guessing can keep the owner out for as long as it goes on, because each wrong code after a wait starts a new one. The
  phone hears about each new wait. To end it, stop the agent, then delete `~/.local/state/pi-door/state.json` on the Pi. That needs the
  second way in below.
- It does not help when T3 is down either. The owner needs a second way in for that, such as an SSH app on the phone.
