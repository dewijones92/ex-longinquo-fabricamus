#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)
. "$here/pi-key.sh"
umask 077

stop() {
  echo "❌ $*" >&2
  exit 1
}

show_line_for_the_pi() {
  local address
  address=$(pi_address) || stop "Could not work out the Pi's address"
  echo "The Pi must be told about the public half of the key once. This line goes in ~/.ssh/authorized_keys there:"
  echo "from=\"${address%.*.*}.0.0/16\",no-agent-forwarding,no-port-forwarding,no-X11-forwarding $(cat "$PI_KEY.pub")"
}

make_key() {
  local new=$PI_KEY.new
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
  echo "✅ The key is made"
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
if ! ssh-add -q -t "$PI_UNLOCKED_SECONDS" "$PI_KEY"; then
  ! pi_is_unlocked || stop "Wrong password. The Pi is still open from the last time. To lock it: unlock-pi --lock"
  stop "Wrong password, so the Pi is still locked"
fi
echo "🔓 Unlocked for $((PI_UNLOCKED_SECONDS / 60)) minutes. To lock it sooner: unlock-pi --lock"
if ! name=$("$here/on-pi.sh" hostname); then
  show_line_for_the_pi
  stop "The key is unlocked, but the Pi did not let it in. If it does not have that line yet, add it and try again"
fi
echo "✅ Connected to $name"
