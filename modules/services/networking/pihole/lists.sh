ready=0
for _ in $(seq 60); do
  if curl -s -o /dev/null "$api/auth" && [ -s "$cli_pw" ]; then
    ready=1
    break
  fi
  sleep 1
done

if [ "$ready" -ne 1 ]; then
  echo "Pi-hole API or cli_pw did not become ready in time" >&2
  exit 1
fi

sid=$(jq -n --rawfile password "$cli_pw" '{password: ($password | rtrimstr("\n"))}' |
  curl -sS --fail -X POST "$api/auth" --data @- | jq -er '.session.sid // empty')

logout() {
  curl -sS -X DELETE "$api/auth" -H "sid: $sid" >/dev/null || true
}
trap logout EXIT

present=$(curl -sS --fail "$api/lists?type=block" -H "sid: $sid" | jq -r '.lists[].address')
changed=0

while IFS= read -r address; do
  [ -n "$address" ] || continue
  grep -Fxq -- "$address" "$declared" && continue
  encoded=$(printf '%s' "$address" | jq -sRr @uri)
  curl -sS --fail -X DELETE "$api/lists/$encoded?type=block" -H "sid: $sid" >/dev/null
  echo "removed $address"
  changed=1
done <<<"$present"

while IFS= read -r address; do
  [ -n "$address" ] || continue
  printf '%s\n' "$present" | grep -Fxq -- "$address" && continue
  jq -n --arg address "$address" '{address: $address, type: "block", enabled: true, comment: ""}' |
    curl -sS --fail -X POST "$api/lists?type=block" -H "sid: $sid" --data @- >/dev/null
  echo "added $address"
  changed=1
done <"$declared"

if [ "$changed" -eq 1 ]; then
  pihole -g
  pid=$(systemctl show --property MainPID --value pihole-ftl.service)
  if [ "${pid:-0}" -gt 0 ]; then
    kill -s SIGRTMIN "$pid"
  fi
fi
