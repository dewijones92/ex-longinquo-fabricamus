#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)
. "$here/pi-door.sh"

if [ "$#" -eq 0 ]; then
  echo "usage: on-pi '<command>'" >&2
  exit 2
fi
if [ ! -f "$PI_KEY" ]; then
  echo "🔒 The Pi is locked, and it does not know this container yet. Ask the owner to open the terminal in T3 and type: unlock-pi" >&2
  exit 77
fi
ask_the_pi "$*"
