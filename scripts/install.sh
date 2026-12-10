#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

need() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "error: required command not found: $1" >&2
    exit 1
  }
}

need docker
docker compose version >/dev/null 2>&1 || {
  echo "error: docker compose is required" >&2
  exit 1
}

mkdir -p volumes/foundry_data volumes/cloudflare_config

if [[ ! -f .env ]]; then
  cp .env.example .env
  echo "created .env — set FOUNDRY_HOSTNAME, then re-run."
  NEED_EDIT=1
fi

if [[ ! -f foundry_secrets.json ]]; then
  cp foundry_secrets.json.example foundry_secrets.json
  echo "created foundry_secrets.json — fill in credentials, then re-run."
  NEED_EDIT=1
fi

# shellcheck disable=SC1091
set -a
source .env
set +a

TUNNEL_MODE="${TUNNEL_MODE:-external}"
COMPOSE_PROFILES_ARGS=()

if [[ "${FOUNDRY_HOSTNAME:-}" == "vtt.example.com" || -z "${FOUNDRY_HOSTNAME:-}" ]]; then
  echo "error: set FOUNDRY_HOSTNAME in .env to your real hostname." >&2
  NEED_EDIT=1
fi

if grep -q '<foundryvtt.com' foundry_secrets.json 2>/dev/null || grep -q '<setup-screen' foundry_secrets.json 2>/dev/null; then
  echo "error: replace placeholders in foundry_secrets.json." >&2
  NEED_EDIT=1
fi

if [[ "$TUNNEL_MODE" == "bundled" ]]; then
  if [[ ! -f volumes/cloudflare_config/config.yml ]]; then
    cp volumes/cloudflare_config/config.yml.example volumes/cloudflare_config/config.yml
    echo "created volumes/cloudflare_config/config.yml — set tunnel ID and hostname, then re-run."
    NEED_EDIT=1
  fi
  if grep -q '<tunnel-id>' volumes/cloudflare_config/config.yml 2>/dev/null; then
    echo "error: replace <tunnel-id> in volumes/cloudflare_config/config.yml." >&2
    NEED_EDIT=1
  fi
  if [[ ! -f volumes/cloudflare_config/tunnel_creds.json ]]; then
    echo "error: missing volumes/cloudflare_config/tunnel_creds.json (cloudflared tunnel create)." >&2
    NEED_EDIT=1
  fi
  COMPOSE_PROFILES_ARGS=(--profile bundled-tunnel)
elif [[ "$TUNNEL_MODE" != "external" ]]; then
  echo "error: TUNNEL_MODE must be external or bundled (got: $TUNNEL_MODE)" >&2
  exit 1
fi

if [[ "${NEED_EDIT:-0}" == "1" ]]; then
  exit 1
fi

docker compose pull foundry
docker compose "${COMPOSE_PROFILES_ARGS[@]}" up --detach

echo
echo "Foundry listens on http://127.0.0.1:30000 on this host."
if [[ "$TUNNEL_MODE" == "external" ]]; then
  echo "Point your Cloudflare tunnel public hostname at that URL (see README: existing tunnel)."
else
  echo "Reach players at https://${FOUNDRY_HOSTNAME}"
fi
echo "Cloudflare: cache bypass + no JS minify for ${FOUNDRY_HOSTNAME} (WebSockets)."
echo "Logs: docker compose logs -f foundry"