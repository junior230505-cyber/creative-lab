#!/bin/bash
echo "=== Active color: $(cat active_color.txt 2>/dev/null || echo unknown) ==="
echo
echo "=== Containers ==="
docker ps --filter name=app-blue --filter name=app-green --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}\t{{.Image}}"
echo
echo "=== Nginx response ==="
curl -s http://localhost/ || echo "Nginx not responding"
echo
