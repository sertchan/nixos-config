usage="usage: sudo reality-link <name from modules.services.realityProxy.users>"
name=${1:?$usage}

if [ "$(id -u)" -ne 0 ]; then
  echo "reality-link reads the client secrets in $dir, run it with sudo" >&2
  exit 1
fi
if [ ! -s "$dir/users/$name" ]; then
  echo "$dir/users/$name is missing. Add $name to modules.services.realityProxy.users and activate" >&2
  exit 1
fi

case "$endpoint" in
  *:*) host="[$endpoint]" ;;
  *) host=$endpoint ;;
esac

uuid=$(cat "$dir/users/$name")
public_key=$(cat "$dir/public_key")
short_id=$(cat "$dir/short_id")

link="vless://$uuid@$host:$port?encryption=none&flow=xtls-rprx-vision&security=reality&sni=$camouflage&fp=$fingerprint&pbk=$public_key&sid=$short_id&type=tcp#$name"
printf '%s\n' "$link" | qrencode -t ansiutf8
unset link uuid
echo "Scan the code in sing-box MT"
