#!/usr/bin/env bash
# Diagnose whether NEXT_PUBLIC_* from env/dev.env is wired + baked into web.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
# shellcheck source=lib-public-env.sh
source "$ROOT/scripts/lib-public-env.sh"

ENV_FILE="${1:-$ROOT/env/dev.env}"
COMPOSE_FILE="$ROOT/compose.yaml"

[[ -f "$ENV_FILE" ]] || { echo "Missing $ENV_FILE"; exit 1; }
[[ -f "$COMPOSE_FILE" ]] || { echo "Missing $COMPOSE_FILE"; exit 1; }

echo "==> File: $ENV_FILE"
assert_compose_covers_public_env "$ENV_FILE" "$COMPOSE_FILE"

echo
echo "==> Running web container bake check"
if docker compose --env-file env/dev.env -f compose.yaml ps --status running web 2>/dev/null | grep -q web; then
  verify_web_public_bake "$ENV_FILE" || true
else
  echo "web container not running — skip bake check."
fi

echo
echo "Cheat sheet after editing env/dev.env:"
echo "  Runtime-only keys (API_KEY, GOOGLE_CLIENT_ID, secrets, …):"
echo "    docker compose --env-file env/dev.env up -d --force-recreate api worker web"
echo "  Any NEXT_PUBLIC_* change (REQUIRED rebuild):"
echo "    ./scripts/apply-dev-env.sh"
