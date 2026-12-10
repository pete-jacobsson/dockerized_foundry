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
  echo "created .env — set FOUNDRY_HOSTNAME to your public hostname, then re-run."
  NEED_EDIT=1
fi

if [[ ! -f foundry_secrets.json ]]; then
  cp foundry_secrets.json.example foundry_secrets.json
  echo "created foundry_secrets.json — fill in foundryvtt.com credentials and admin key, then re-run."
  NEED_EDIT=1
fi

if [[ ! -f volumes/cloudflare_config/config.yml ]]; then
  cp volumes/cloudflare_config/config.yml.example volumes/cloudflare_config/config.yml
  echo "created volumes/cloudflare_config/config.yml — set tunnel ID and hostname, then re-run."
  NEED_EDIT=1
fi

# shellcheck disable=SC1091
set -a
source .env
set +a

if [[ "${FOUNDRY_HOSTNAME:-}" == "vtt.example.com" || -z "${FOUNDRY_HOSTNAME:-}" ]]; then
  echo "error: set FOUNDRY_HOSTNAME in .env to your real hostname (not vtt.example.com)." >&2
  NEED_EDIT=1
fi

if grep -q '<foundryvtt.com' foundry_secrets.json || grep -q '<setup-screen' foundry_secrets.json; then
  echo "error: replace placeholders in foundry_secrets.json." >&2
  NEED_EDIT=1
fi

if grep -q '<tunnel-id>' volumes/cloudflare_config/config.yml; then
  echo "error: replace <tunnel-id> in volumes/cloudflare_config/config.yml." >&2
  echo
  echo "  One-time Cloudflare tunnel (needs cloudflared on the host):"
  echo "    cloudflared tunnel login"
  echo "    cloudflared tunnel create --credentials-file ./volumes/cloudflare_config/tunnel_creds.json vtt"
  echo "    # paste the printed UUID into config.yml as tunnel:"
  echo "    cloudflared tunnel route dns vtt ${FOUNDRY_HOSTNAME:-vtt.example.com}"
  echo
  NEED_EDIT=1
fi

if [[ ! -f volumes/cloudflare_config/tunnel_creds.json ]]; then
  echo "error: missing volumes/cloudflare_config/tunnel_creds.json (from cloudflared tunnel create)." >&2
  NEED_EDIT=1
fi

if [[ "${NEED_EDIT:-0}" == "1" ]]; then
  exit 1
fi

docker compose pull
docker compose up --detach

echo
echo "Foundry should be reachable at https://${FOUNDRY_HOSTNAME}"
echo "In Cloudflare: cache bypass + no JS minify for that hostname (WebSockets)."
echo "Logs: docker compose logs -f foundry cloudflared"
