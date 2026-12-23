#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)
. "$here/pi-door.sh"

stop() {
  echo "❌ $*" >&2
  exit 1
}

case "${1:-}" in
  --lock)
    [ -f "$PI_KEY" ] || stop "This container has no key to the Pi, so there is nothing to lock"
    ask_the_pi 'pi-door lock' || stop "Could not reach the Pi to lock it"
    exit
    ;;
  "") ;;
  *) stop "usage: unlock-pi, or unlock-pi --lock" ;;
esac

[ -t 0 ] || stop "This needs a person and a terminal. Open the terminal in T3 and type: unlock-pi"
if [ ! -f "$PI_KEY" ]; then
  install -d -m 700 "$(dirname "$PI_KEY")"
  ssh-keygen -q -t ed25519 -N '' -C ex-longinquo-fabricamus -f "$PI_KEY" || stop "Could not make a key"
fi
read -rp "🔢 The 6 digits from your authenticator app: " code
status=0
ask_the_pi 'pi-door unlock' <<<"$code" || status=$?
if [ "$status" -eq 255 ]; then
  address=$(pi_address)
  echo "The Pi did not let this container in. If it does not know it yet, this line goes in ~/.ssh/authorized_keys on the Pi:" >&2
  echo "restrict,from=\"${address%.*.*}.0.0/16\",command=\"/usr/local/bin/pi-door\" $(cat "$PI_KEY.pub")" >&2
fi
exit "$status"
