#!/usr/bin/env bash
set -u
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE_FILE="${STATE_FILE:-/var/lib/blue-green-bg/active_color.txt}"

if [[ -r "$STATE_FILE" ]]; then
  ACTIVE_COLOR="$(tr -d '\r\n' < "$STATE_FILE")"
else
  ACTIVE_COLOR="unknown"
fi

case "$ACTIVE_COLOR" in
  blue) ACTIVE_PORT=3001 ;;
  green) ACTIVE_PORT=3002 ;;
  *) ACTIVE_PORT="unknown" ;;
esac

echo "=== Blue-Green status ==="
echo "State file: $STATE_FILE"
echo "Active color: $ACTIVE_COLOR (port $ACTIVE_PORT)"
echo
echo "=== Containers ==="
docker ps -a --filter name=app- \
  --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}\t{{.Image}}' || true

echo
echo "=== Direct health checks ==="
for color_port in blue:3001 green:3002; do
  color="${color_port%%:*}"
  port="${color_port##*:}"
  printf '%s: ' "$color"
  curl --connect-timeout 2 --max-time 4 -fsS "http://127.0.0.1:${port}/health" || echo "not responding"
done

echo
echo "=== Nginx public health check ==="
curl --connect-timeout 2 --max-time 5 -fsS -H 'Host: localhost' http://127.0.0.1/health || echo "Nginx not responding"
echo
