if pgrep -x wofi >/dev/null; then
  pkill -x wofi || true
else
  exec wofi --show drun
fi
