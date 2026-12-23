#!/bin/sh
set -e
# Create the network, then start the hardened OpenClaw gateway container.
# Prereqs: image built (docker build -t openclaw-sandbox:latest scripts/), egress unit installed,
# UFW rule:  sudo ufw allow from 172.31.0.0/24 to any port 11434 proto tcp
# STATE must be a directory owned by uid 1000 holding a copy of openclaw.json.
STATE="${STATE:-$HOME/openclaw-container/state}"
docker network inspect openclaw-sbx >/dev/null 2>&1 || docker network create --subnet 172.31.0.0/24 openclaw-sbx
exec docker run -d --name openclaw --restart unless-stopped \
  --network openclaw-sbx --add-host=host.docker.internal:host-gateway \
  -p 127.0.0.1:18789:18789 \
  --read-only --tmpfs /tmp --tmpfs /home/node/.cache:uid=1000,gid=1000 \
  --cap-drop ALL --security-opt no-new-privileges --pids-limit 512 --memory 4g \
  -v "$STATE":/home/node/.openclaw \
  -v /run/netrepair:/run/netrepair:ro \
  openclaw-sandbox:latest
