#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)
. "$here/pi-key.sh"
umask 077

stop() {
  echo "❌ $*" >&2
  exit 1
}

make_key() {
  local new=$PI_KEY.new
  local address
  address=$(pi_address) || stop "Could not work out the Pi's address"
  mkdir -p "$(dirname "$PI_KEY")"
  rm -f "$new" "$new.pub"
  echo "🔑 There is no key yet, so this makes one. Choose a long password, such as four random words, and keep it in your password manager."
  ssh-keygen -q -t ed25519 -a 200 -C ex-longinquo-fabricamus -f "$new" || stop "No key was made"
  if ssh-keygen -y -P '' -f "$new" >/dev/null 2>&1; then
    rm -f "$new" "$new.pub"
    stop "A key without a password would always be unlocked. Run unlock-pi again and choose one"
  fi
  mv "$new.pub" "$PI_KEY.pub"
  mv "$new" "$PI_KEY"
  echo "✅ The key is made. The Pi must be told about its public half once. Add this line to ~/.ssh/authorized_keys there:"
  echo "from=\"${address%.*.*}.0.0/16\",no-agent-forwarding,no-port-forwarding,no-X11-forwarding $(cat "$PI_KEY.pub")"
}

start_holder() {
  local folder
  local status=0
  folder=$(dirname "$PI_KEY_SOCKET")
  ssh-add -l >/dev/null 2>&1 || status=$?
  [ "$status" -eq 2 ] || return 0
  mkdir -p "$folder"
  [ -O "$folder" ] || stop "$folder belongs to someone else"
  rm -f "$PI_KEY_SOCKET"
  ssh-agent -a "$PI_KEY_SOCKET" -t "$PI_UNLOCKED_SECONDS" >/dev/null || stop "The program that holds the key did not start"
}

case "${1:-}" in
  --lock)
    ssh-add -D >/dev/null 2>&1 || true
    ! pi_is_unlocked || stop "The Pi is still unlocked"
    echo "🔒 The Pi is locked"
    exit
    ;;
  "") ;;
  *) stop "usage: unlock-pi, or unlock-pi --lock" ;;
esac

[ -t 0 ] || stop "This needs a person and a terminal. Open the terminal in T3 and type: unlock-pi"
[ -f "$PI_KEY" ] || make_key
start_holder
ssh-add -q -t "$PI_UNLOCKED_SECONDS" "$PI_KEY" || stop "Wrong password, so the Pi is still locked"
echo "🔓 Unlocked until $(date -d "+$PI_UNLOCKED_SECONDS seconds" +%H:%M). To lock it sooner: unlock-pi --lock"
name=$("$here/on-pi.sh" hostname) || stop "The key is unlocked, but the Pi did not let it in. Does the Pi know the public half, $PI_KEY.pub?"
echo "✅ Connected to $name"
