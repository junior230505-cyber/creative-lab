#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE_DIR="/var/lib/blue-green-bg"
STATE_FILE="${STATE_DIR}/active_color.txt"

cd "$ROOT_DIR"

if [[ -e "$STATE_FILE" ]]; then
  echo "Deployment state already exists at $STATE_FILE."
  echo "This script is for first-time initialization and will not replace running containers."
  echo "Use Jenkins for subsequent releases."
  exit 1
fi

command -v docker >/dev/null || { echo 'Docker is not installed.' >&2; exit 1; }
command -v nginx >/dev/null || { echo 'Nginx is not installed.' >&2; exit 1; }

# Migrate an already-running installation without restarting either container.
HAS_BLUE=0
HAS_GREEN=0
docker container inspect app-blue >/dev/null 2>&1 && HAS_BLUE=1 || true
docker container inspect app-green >/dev/null 2>&1 && HAS_GREEN=1 || true
if [[ "$HAS_BLUE" -eq 1 || "$HAS_GREEN" -eq 1 ]]; then
  echo 'Existing containers detected. Verifying the currently served Nginx color...'
  CURRENT_HEALTH="$(curl --connect-timeout 2 --max-time 5 -fsS -H 'Host: localhost' http://127.0.0.1/health)" || {
    echo 'Nginx health endpoint is unavailable; refusing to guess the active color.' >&2
    exit 1
  }
  ACTIVE_COLOR="$(printf '%s' "$CURRENT_HEALTH" | sed -n 's/.*"color":"\([^"]*\)".*/\1/p')"
  case "$ACTIVE_COLOR" in
    blue) ACTIVE_PORT=3001; HAS_ACTIVE="$HAS_BLUE" ;;
    green) ACTIVE_PORT=3002; HAS_ACTIVE="$HAS_GREEN" ;;
    *) echo "Cannot determine active color from Nginx response: $CURRENT_HEALTH" >&2; exit 1 ;;
  esac
  if [[ "$HAS_ACTIVE" -ne 1 ]] || ! curl --connect-timeout 2 --max-time 4 -fsS "http://127.0.0.1:${ACTIVE_PORT}/health" | grep -q "\"color\":\"${ACTIVE_COLOR}\""; then
    echo "Nginx reports ${ACTIVE_COLOR}, but its container/health check is unavailable. State was not changed." >&2
    exit 1
  fi
  sudo mkdir -p "$STATE_DIR"
  printf '%s\n' "$ACTIVE_COLOR" | sudo tee "$STATE_FILE" >/dev/null
  sudo chmod 0644 "$STATE_FILE"
  echo "Existing installation migrated safely: ${ACTIVE_COLOR} is active. No containers were restarted."
  STATE_FILE="$STATE_FILE" "$ROOT_DIR/scripts/status.sh"
  exit 0
fi

sudo mkdir -p "$STATE_DIR"
sudo chmod 0755 "$STATE_DIR"

CREATED_BLUE=0
CREATED_GREEN=0
DEFAULT_SITE_TARGET=""
if [[ -L /etc/nginx/sites-enabled/default ]]; then
  DEFAULT_SITE_TARGET="$(readlink /etc/nginx/sites-enabled/default)"
fi
cleanup_on_error() {
  echo 'Initialization failed. Removing containers created by this script.' >&2
  if [[ "$CREATED_BLUE" -eq 1 ]]; then docker rm -f app-blue >/dev/null 2>&1 || true; fi
  if [[ "$CREATED_GREEN" -eq 1 ]]; then docker rm -f app-green >/dev/null 2>&1 || true; fi
  if [[ -n "$DEFAULT_SITE_TARGET" && ! -e /etc/nginx/sites-enabled/default ]]; then
    sudo ln -s "$DEFAULT_SITE_TARGET" /etc/nginx/sites-enabled/default || true
  fi
  sudo rm -f "$STATE_FILE"
}
trap cleanup_on_error ERR

echo '>>> Build application image'
docker build -t blue-green-app:blue-1.0.0 -t blue-green-app:blue ./app
docker build -t blue-green-app:green-1.0.0 -t blue-green-app:green ./app

echo '>>> Start BLUE and GREEN baseline containers'
docker run -d --name app-blue -p 3001:3000 \
  -e COLOR=blue -e APP_VERSION=1.0.0 -e PORT=3000 \
  --restart unless-stopped blue-green-app:blue-1.0.0
CREATED_BLUE=1

docker run -d --name app-green -p 3002:3000 \
  -e COLOR=green -e APP_VERSION=1.0.0 -e PORT=3000 \
  --restart unless-stopped blue-green-app:green-1.0.0
CREATED_GREEN=1

for port in 3001 3002; do
  ok=0
  for attempt in $(seq 1 20); do
    if curl -fsS "http://127.0.0.1:${port}/health" >/dev/null; then ok=1; break; fi
    sleep 1
  done
  [[ "$ok" -eq 1 ]] || { echo "Health check failed on port $port" >&2; false; }
done

echo blue | sudo tee "$STATE_FILE" >/dev/null
sudo chmod 0644 "$STATE_FILE"

# Generate the initial Nginx proxy from the persistent active-color state.
STATE_FILE="$STATE_FILE" "$ROOT_DIR/scripts/generate-nginx-conf.sh"
sudo nginx -t
sudo systemctl reload nginx

# Verify that the public endpoint reaches BLUE before declaring initialization complete.
curl -fsS -H 'Host: localhost' http://127.0.0.1/health | grep -q '"color":"blue"'
trap - ERR

echo
echo '=== Infrastructure initialized: BLUE is active, GREEN is ready ==='
STATE_FILE="$STATE_FILE" "$ROOT_DIR/scripts/status.sh"
