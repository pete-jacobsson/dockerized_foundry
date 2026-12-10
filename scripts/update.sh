#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

docker compose pull
docker compose up --detach --remove-orphans

echo "updated. GUI software update is disabled; this image pull is the supported path."
echo "logs: docker compose logs -f foundry cloudflared"
