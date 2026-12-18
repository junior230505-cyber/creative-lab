#!/bin/bash
set -e

echo ">>> Building images..."
docker build -t blue-green-app:blue ./app
docker build -t blue-green-app:green ./app

echo ">>> Starting app-blue (port 3001)..."
docker rm -f app-blue 2>/dev/null || true
docker run -d \
  --name app-blue \
  -p 3001:3000 \
  -e COLOR=blue \
  -e APP_VERSION=1.0.0 \
  -e PORT=3000 \
  --restart unless-stopped \
  blue-green-app:blue

echo ">>> Starting app-green (port 3002)..."
docker rm -f app-green 2>/dev/null || true
docker run -d \
  --name app-green \
  -p 3002:3000 \
  -e COLOR=green \
  -e APP_VERSION=1.0.0 \
  -e PORT=3000 \
  --restart unless-stopped \
  blue-green-app:green

echo "blue" > active_color.txt

echo ">>> Generating Nginx config..."
./scripts/generate-nginx-conf.sh

echo ">>> Reloading Nginx..."
sudo nginx -t && sudo systemctl reload nginx

echo
echo "=== Infrastructure is ready ==="
./scripts/status.sh
