#!/usr/bin/env bash
# Rebuild backend image from the on-disk mylelangbackend checkout, then run
# db:seed:demo-ready. Fixes "Missing script: db:seed:demo-ready" when the host
# already has the script but the running image was built earlier.
#
# Usage (from anywhere):
#   /opt/mylelang/mylelang-infra/scripts/seed-demo-ready.sh
# Optional: DEMO_SEED_PULL=1 to git pull --ff-only backend first.
set -euo pipefail

ROOT="${MYLELANG_ROOT:-/opt/mylelang}"
INFRA_DIR="$ROOT/mylelang-infra"
BACKEND_DIR="$ROOT/mylelangbackend"
ENV_FILE="$INFRA_DIR/env/dev.env"
SCRIPT_NAME='db:seed:demo-ready'

log() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
die() { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

[ -f "$ENV_FILE" ] || die "Missing $ENV_FILE"
[ -d "$BACKEND_DIR" ] || die "Missing backend checkout $BACKEND_DIR"
[ -f "$BACKEND_DIR/package.json" ] || die "Missing $BACKEND_DIR/package.json"

if [[ "${DEMO_SEED_PULL:-0}" == "1" ]]; then
  log "Pulling backend (ff-only)"
  git -C "$BACKEND_DIR" pull --ff-only
fi

log "Checking host backend for $SCRIPT_NAME"
if ! grep -q "\"$SCRIPT_NAME\"" "$BACKEND_DIR/package.json"; then
  die "$BACKEND_DIR/package.json has no $SCRIPT_NAME — update mylelangbackend (git fetch && git reset --hard origin/main), then retry"
fi
[ -f "$BACKEND_DIR/packages/database/src/seed-demo-ready.ts" ] \
  || die "Missing seed-demo-ready.ts under $BACKEND_DIR — backend checkout is incomplete"

cd "$INFRA_DIR"
COMPOSE=(docker compose --env-file env/dev.env -f compose.yaml)

log "Building mylelang-backend:dev from $BACKEND_DIR (so npm scripts match host)"
"${COMPOSE[@]}" build api

log "Rolling api/worker onto the new image"
"${COMPOSE[@]}" up -d api worker

log "Verifying script inside image"
if ! "${COMPOSE[@]}" run --rm --entrypoint '' api \
  sh -c "grep -q \"$SCRIPT_NAME\" package.json"; then
  die "Image still missing $SCRIPT_NAME after build — check compose build context path ../mylelangbackend"
fi

log "Running $SCRIPT_NAME (ALLOW_COMPOSE_DEMO_SEED=1)"
"${COMPOSE[@]}" run --rm seed-demo-ready

log "Done"
