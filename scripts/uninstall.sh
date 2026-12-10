#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

PURGE_DATA=0
PURGE_IMAGES=0

for arg in "$@"; do
  case "$arg" in
    --purge-data) PURGE_DATA=1 ;;
    --purge-images) PURGE_IMAGES=1 ;;
    -h|--help)
      echo "Usage: $0 [--purge-data] [--purge-images]"
      echo "  default         stop and remove containers; keep volumes/foundry_data"
      echo "  --purge-data    also delete volumes/foundry_data (worlds, modules)"
      echo "  --purge-images  also remove pulled images"
      exit 0
      ;;
    *)
      echo "unknown argument: $arg" >&2
      exit 1
      ;;
  esac
done

docker compose down

if [[ "$PURGE_DATA" == "1" ]]; then
  rm -rf volumes/foundry_data
  mkdir -p volumes/foundry_data
  echo "removed volumes/foundry_data"
fi

if [[ "$PURGE_IMAGES" == "1" ]]; then
  docker compose down --rmi local || true
fi
