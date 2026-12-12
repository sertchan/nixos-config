usage="usage: sudo wg-peer <name> <id from 2 to 254>"
name=${1:?$usage}
host=${2:?$usage}

case "$host" in
  '' | *[!0-9]*)
    echo "$usage" >&2
    exit 1
    ;;
esac
if [ "$host" -lt 2 ] || [ "$host" -gt 254 ]; then
  echo "$usage" >&2
  exit 1
fi

if [ "$(id -u)" -ne 0 ]; then
  echo "wg-peer reads the server key in $server_key, run it with sudo" >&2
  exit 1
fi
if [ ! -s "$server_key" ]; then
  echo "$server_key is missing, activate the configuration so $unit creates it" >&2
  exit 1
fi

case "$endpoint" in
  *:*) dial="[$endpoint]:$port" ;;
  *) dial="$endpoint:$port" ;;
esac

server_public=$(awg pubkey <"$server_key")
client_private=$(awg genkey)
client_public=$(printf '%s\n' "$client_private" | awg pubkey)

{
  printf '[Interface]\nPrivateKey = %s\nAddress = %s.%s/32\nDNS = %s\n' \
    "$client_private" "$address_prefix" "$host" "$dns"
  cat "$obfuscation"
  printf '\n[Peer]\nPublicKey = %s\nEndpoint = %s\nAllowedIPs = 0.0.0.0/0, ::/0\n' \
    "$server_public" "$dial"
} | qrencode -t ansiutf8
unset client_private

printf '\nScan the code in AmneziaWG, then add this to modules.services.wireguardServer.peers:\n\n  %s = {\n    id = %s;\n    publicKey = "%s";\n  };\n' \
  "$name" "$host" "$client_public"
