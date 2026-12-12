usage="usage: sudo reality-link <name from modules.services.realityProxy.users>"
name=${1:?$usage}
wait_seconds=300

if [ "$(id -u)" -ne 0 ]; then
  echo "reality-link reads the client secrets in $dir, run it with sudo" >&2
  exit 1
fi
if [ ! -s "$dir/users/$name" ]; then
  echo "$dir/users/$name is missing. Add $name to modules.services.realityProxy.users and activate" >&2
  exit 1
fi

lan=$(ip route get 192.0.2.1 | awk '{for (i = 1; i < NF; i++) if ($i == "src") {print $(i + 1); exit}}')
if [ -z "$lan" ]; then
  echo "no IPv4 route, connect to the network the phone is on" >&2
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

sed -e "s|@UUID@|$(cat "$dir/users/$name")|" \
  -e "s|@PUBLIC_KEY@|$(cat "$dir/public_key")|" \
  -e "s|@SHORT_ID@|$(cat "$dir/short_id")|" \
  "$template" >"$work/profile.json"

token=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
port=$(shuf -i 40000-59999 -n 1)

handle=$(nft --echo --handle insert rule inet nixos-fw input-allow tcp dport "$port" accept |
  sed -n 's/.*# handle \([0-9]*\)$/\1/p')

PROFILE=$work/profile.json TOKEN=$token SERVED=$work/served \
  socat "TCP-LISTEN:$port,bind=$lan,reuseaddr,fork" "EXEC:$respond" &
server=$!

url="http://$lan:$port/$token"
import="sing-box://import-remote-profile?url=$(printf '%s' "$url" | jq -sRr @uri)#$name"
printf '%s\n' "$import" | qrencode -t ansiutf8
echo "Scan the code in sing-box MT and turn Auto Update off before Create"
echo "The profile is served on $lan:$port for $wait_seconds seconds or until the phone fetches it"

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
