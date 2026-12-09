#!/usr/bin/env bash
# Apply env/dev.env changes on the VPS.
#
# Why this exists:
#   - Most secrets are read at container *runtime* → recreate is enough.
#   - NEXT_PUBLIC_* is baked into the Next.js image at *build* time → recreate
#     alone leaves the old value in the browser bundle (classic Google-login
#     "belum dikonfigurasi" trap).
#
# Usage:
#   ./scripts/apply-dev-env.sh              # validate + rebuild web + recreate apps
#   ./scripts/apply-dev-env.sh --check-only  # diagnose only
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
# shellcheck source=lib-public-env.sh
source "$ROOT/scripts/lib-public-env.sh"

ENV_FILE="$ROOT/env/dev.env"
COMPOSE_FILE="$ROOT/compose.yaml"
COMPOSE=(docker compose --env-file env/dev.env -f compose.yaml)
CHECK_ONLY=0

for arg in "$@"; do
  case "$arg" in
    --check-only) CHECK_ONLY=1 ;;
    -h|--help)
      sed -n '2,16p' "$0"
      exit 0
      ;;
    *)
      echo "Unknown arg: $arg (try --check-only)"
      exit 1
      ;;
  esac
done

[[ -f "$ENV_FILE" ]] || { echo "Missing $ENV_FILE"; exit 1; }

log() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }

log "Checking NEXT_PUBLIC_* wiring (compose build args)"
assert_compose_covers_public_env "$ENV_FILE" "$COMPOSE_FILE"

if [[ "$CHECK_ONLY" -eq 1 ]]; then
  log "Bake status of running web (if any)"
  verify_web_public_bake "$ENV_FILE" || true
  exit 0
fi

log "Rebuilding web image (NEXT_PUBLIC_* bake)"
# --no-cache avoids reusing a layer that still has the previous public env.
"${COMPOSE[@]}" build --no-cache web

log "Recreating app services so runtime env is picked up"
"${COMPOSE[@]}" up -d --force-recreate --no-deps api worker web

log "Verifying Google client id bake (if configured)"
verify_web_public_bake "$ENV_FILE"

log "Done. Hard-refresh the browser (or open a private window)."
"${COMPOSE[@]}" ps api worker web
