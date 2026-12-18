#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE_FILE="${STATE_FILE:-/var/lib/blue-green-bg/active_color.txt}"
ACTIVE_COLOR="$(tr -d '\r\n' < "$STATE_FILE")"

case "$ACTIVE_COLOR" in
  blue) PORT=3001 ;;
  green) PORT=3002 ;;
  *) echo "Invalid active color: $ACTIVE_COLOR" >&2; exit 1 ;;
esac

if [[ -d /etc/nginx/sites-available && -d /etc/nginx/sites-enabled ]]; then
  CONFIG_DIR=/etc/nginx/sites-available
  CONFIG_FILE=blue-green
  ENABLED_DIR=/etc/nginx/sites-enabled
  LISTEN_DIRECTIVE='listen 80 default_server;'
  # The packaged default site otherwise catches requests sent to the server IP.
  if [[ -L "$ENABLED_DIR/default" ]]; then
    sudo rm -f "$ENABLED_DIR/default"
  fi
else
  CONFIG_DIR=/etc/nginx/conf.d
  CONFIG_FILE=blue-green.conf
  ENABLED_DIR=''
  LISTEN_DIRECTIVE='listen 80;'
  sudo mkdir -p "$CONFIG_DIR"
fi

TMP_FILE="$(mktemp)"
trap 'rm -f "$TMP_FILE"' EXIT
cat > "$TMP_FILE" <<NGINX
server {
    ${LISTEN_DIRECTIVE}
    server_name _;

    access_log /var/log/nginx/blue-green.access.log;
    error_log /var/log/nginx/blue-green.error.log;

    location / {
        proxy_pass http://127.0.0.1:${PORT};
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_connect_timeout 3s;
        proxy_read_timeout 30s;
    }

    location = /health {
        proxy_pass http://127.0.0.1:${PORT}/health;
        proxy_set_header Host \$host;
        proxy_connect_timeout 3s;
        proxy_read_timeout 5s;
    }
}
NGINX

sudo install -m 0644 "$TMP_FILE" "$CONFIG_DIR/$CONFIG_FILE"
if [[ -n "$ENABLED_DIR" ]]; then
  sudo ln -sfn "$CONFIG_DIR/$CONFIG_FILE" "$ENABLED_DIR/blue-green"
fi

echo "Nginx configured for ${ACTIVE_COLOR} (port ${PORT})"
