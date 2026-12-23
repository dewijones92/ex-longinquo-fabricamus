#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)
. "$here/pi-key.sh"

if [ "$#" -eq 0 ]; then
  echo "usage: on-pi '<command>'" >&2
  exit 2
fi
if ! pi_is_unlocked; then
  echo "🔒 The Pi is locked. Tell the owner what you want to run on it and why, and ask them to open the terminal in T3 and type: unlock-pi" >&2
  echo "The password goes in that terminal, never in a chat. Once they say it is unlocked, run this again." >&2
  exit 77
fi
if ! address=$(pi_address); then
  echo "❌ Could not work out the Pi's address from $ROUTES_FILE" >&2
  exit 1
fi
exec ssh -p "$PI_PORT" \
  -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=15 -o LogLevel=ERROR \
  -o IdentityFile="$PI_KEY.pub" -o IdentitiesOnly=yes -o IdentityAgent="$PI_KEY_SOCKET" \
  -o HostKeyAlias=raspberry-pi -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="$PI_KEY.known_hosts" \
  "$PI_USER@$address" "$*"
