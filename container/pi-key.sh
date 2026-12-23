: "${PI_KEY:=$HOME/.ssh/raspberry-pi}"
: "${PI_KEY_SOCKET:=/tmp/pi-key-$(id -u)/agent}"
: "${PI_USER:=pi}"
: "${PI_PORT:=22}"
: "${PI_UNLOCKED_SECONDS:=3600}"
: "${ROUTES_FILE:=/proc/net/route}"
export SSH_AUTH_SOCK=$PI_KEY_SOCKET

pi_address() {
  local gateway
  if [ -n "${PI_ADDRESS:-}" ]; then
    echo "$PI_ADDRESS"
    return
  fi
  gateway=$(awk '$2 == "00000000" { print $3; exit }' "$ROUTES_FILE")
  [ "${#gateway}" -eq 8 ] || return 1
  printf '%d.%d.%d.%d\n' "0x${gateway:6:2}" "0x${gateway:4:2}" "0x${gateway:2:2}" "0x${gateway:0:2}"
}

pi_is_unlocked() {
  ssh-add -l >/dev/null 2>&1
}
