: "${PI_KEY:=$HOME/.ssh/raspberry-pi}"
: "${PI_USER:=pi}"
: "${ROUTES_FILE:=/proc/net/route}"

pi_address() {
  local gateway
  gateway=$(awk '$2 == "00000000" { print $3; exit }' "$ROUTES_FILE")
  if [ "${#gateway}" -ne 8 ]; then
    echo "❌ Could not work out the Pi's address from $ROUTES_FILE" >&2
    return 1
  fi
  printf '%d.%d.%d.%d\n' "0x${gateway:6:2}" "0x${gateway:4:2}" "0x${gateway:2:2}" "0x${gateway:0:2}"
}

ask_the_pi() {
  local address
  address=$(pi_address) || return 1
  ssh -T -i "$PI_KEY" \
    -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=15 -o LogLevel=ERROR \
    -o IdentitiesOnly=yes -o IdentityAgent=none \
    -o HostKeyAlias=raspberry-pi -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile="$PI_KEY.known_hosts" \
    "$PI_USER@$address" "$1"
}
