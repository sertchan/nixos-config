usage="usage: sudo reality-link \"<name from modules.services.realityProxy.users>\" [--network-dns]"
name=${1:?$usage}
profile_name=$name
bootstrap_jq=.
case "${2:-}" in
  "") ;;
  --network-dns)
    profile_name="$name (network DNS)"
    bootstrap_jq='.dns.servers |= map(if .tag == "bootstrap" then {type: "local", tag: "bootstrap"} else . end)'
    ;;
  *)
    echo "$usage" >&2
    exit 1
    ;;
esac
wait_seconds=300

if [ "$(id -u)" -ne 0 ]; then
  echo "reality-link reads the client secrets in $dir, run it with sudo" >&2
  exit 1
fi
if ! jq -e --arg name "$name" 'has($name)' "$profiles" >/dev/null; then
  echo "$name is not in modules.services.realityProxy.users. Known clients:" >&2
  jq -r 'keys[]' "$profiles" >&2
  exit 1
fi
if [ ! -s "$dir/users/$name" ]; then
  echo "$dir/users/$name is missing. Activate the configuration that added $name" >&2
  exit 1
fi

lan=$(ip route get 192.0.2.1 | awk '{for (i = 1; i < NF; i++) if ($i == "src") {print $(i + 1); exit}}')
if [ -z "$lan" ]; then
  echo "no IPv4 route, connect to the network the device is on" >&2
  exit 1
fi

work=$(mktemp -d)
handle=""
server=""
cleanup() {
  [ -n "$server" ] && kill "$server" 2>/dev/null
  [ -n "$handle" ] && nft delete rule inet nixos-fw input-allow handle "$handle"
  rm -rf "$work"
}
trap cleanup EXIT

jq --arg name "$name" --arg uuid "$(cat "$dir/users/$name")" \
  --arg public_key "$(cat "$dir/public_key")" --arg short_id "$(cat "$dir/short_id")" \
  -f "$fill" "$profiles" | jq "$bootstrap_jq" >"$work/profile.json"

token=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
port=$(shuf -i 40000-59999 -n 1)

handle=$(nft --echo --handle insert rule inet nixos-fw input-allow tcp dport "$port" accept |
  sed -n 's/.*# handle \([0-9]*\)$/\1/p')

PROFILE=$work/profile.json TOKEN=$token SERVED=$work/served \
  socat "TCP-LISTEN:$port,bind=$lan,reuseaddr,fork" "EXEC:$respond" &
server=$!

url="http://$lan:$port/$token"
import="sing-box://import-remote-profile?url=$(printf '%s' "$url" | jq -sRr @uri)#$(printf '%s' "$profile_name" | jq -sRr @uri)"
printf '%s\n' "$import" | qrencode -t ansiutf8
echo "Scan the code in the sing-box app and turn Auto Update off before Create"
echo "The profile is served on $lan:$port for $wait_seconds seconds or until the device fetches it"

for _ in $(seq "$wait_seconds"); do
  [ -e "$work/served" ] && break
  sleep 1
done

if [ -e "$work/served" ]; then
  sleep 2
  echo "profile fetched, closing port $port"
else
  echo "nothing fetched the profile, closing port $port" >&2
  exit 1
fi
