read -r method path _
headers=0
while IFS= read -r line; do
  line=${line%$'\r'}
  [ -z "$line" ] && break
  headers=$((headers + 1))
  [ "$headers" -le 64 ] || exit 0
done

if [ "$method" = GET ] && [ "$path" = "/$TOKEN" ]; then
  size=$(wc -c <"$PROFILE")
  printf 'HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: %s\r\nConnection: close\r\n\r\n' "$size"
  cat "$PROFILE"
  : >"$SERVED"
else
  printf 'HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n'
fi
