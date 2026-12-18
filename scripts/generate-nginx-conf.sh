#!/bin/bash
ACTIVE=$(cat active_color.txt 2>/dev/null || echo "blue")

if [ "$ACTIVE" = "blue" ]; then
  PORT=3001
else
  PORT=3002
fi

sudo tee /etc/nginx/sites-available/blue-green > /dev/null <<EOT
server {
    listen 80;
    server_name localhost;

    location / {
        proxy_pass http://127.0.0.1:${PORT};
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
    }

    location /health {
        proxy_pass http://127.0.0.1:${PORT};
    }
}
EOT


sudo ln -sf /etc/nginx/sites-available/blue-green /etc/nginx/sites-enabled/blue-green 2>/dev/null || true

echo "Nginx config generated for $ACTIVE (port $PORT)"
