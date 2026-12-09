#!/usr/bin/env bash
# Shared helpers for NEXT_PUBLIC_* bake checks (sourced by other scripts).
# NEXT_PUBLIC_* is compiled into the Next.js image at build time. Putting a
# value in env/dev.env alone does NOT update a running web container.

list_next_public_keys_from_env() {
  local env_file="$1"
  grep -E '^NEXT_PUBLIC_[A-Z0-9_]+=' "$env_file" \
    | cut -d= -f1 \
    | sort -u
}

list_next_public_keys_from_compose_build_args() {
  local compose_file="$1"
  # Match keys under services.web.build.args (best-effort scan of the file).
  grep -E '^\s+NEXT_PUBLIC_[A-Z0-9_]+:' "$compose_file" \
    | sed -E 's/^[[:space:]]*(NEXT_PUBLIC_[A-Z0-9_]+):.*/\1/' \
    | sort -u
}

env_value() {
  local env_file="$1" key="$2"
  grep -E "^${key}=" "$env_file" | head -1 | cut -d= -f2-
}

# Exit 1 if env declares a NEXT_PUBLIC_* key that compose does not pass as a
# web build arg. Empty values are still listed (so new keys are not forgotten).
# Compatible with macOS Bash 3.2 (no mapfile).
assert_compose_covers_public_env() {
  local env_file="$1" compose_file="$2"
  local missing=0
  local key val in_compose
  local compose_keys
  compose_keys="$(list_next_public_keys_from_compose_build_args "$compose_file")"

  if [[ -z "$(list_next_public_keys_from_env "$env_file")" ]]; then
    echo "No NEXT_PUBLIC_* keys found in $env_file"
    return 0
  fi

  echo "NEXT_PUBLIC_* bake wiring check:"
  printf '  %-40s %-10s %s\n' "KEY" "IN_COMPOSE" "ENV_VALUE"
  while IFS= read -r key; do
    [[ -z "$key" ]] && continue
    in_compose="no"
    val="$(env_value "$env_file" "$key")"
    if printf '%s\n' "$compose_keys" | grep -qx "$key"; then
      in_compose="yes"
    else
      missing=1
    fi
    if [[ -n "$val" ]]; then
      printf '  %-40s %-10s %s\n' "$key" "$in_compose" "set(${#val} chars)"
    else
      printf '  %-40s %-10s %s\n' "$key" "$in_compose" "empty"
    fi
  done < <(list_next_public_keys_from_env "$env_file")

  if [[ "$missing" -ne 0 ]]; then
    echo
    echo "ERROR: env/dev.env has NEXT_PUBLIC_* keys that compose.yaml does NOT"
    echo "pass as services.web.build.args. Those values will NEVER reach the"
    echo "browser until compose.yaml is updated and web is rebuilt."
    echo "Fix compose.yaml, then: ./scripts/apply-dev-env.sh"
    return 1
  fi
  return 0
}

# Returns 0 if the running web image appears to contain the expected marker.
# For Google: marker is apps.googleusercontent.com when CLIENT_ID is set.
verify_web_public_bake() {
  local env_file="$1"
  local google_id
  google_id="$(env_value "$env_file" "NEXT_PUBLIC_GOOGLE_CLIENT_ID")"
  if [[ -z "$google_id" ]]; then
    echo "NEXT_PUBLIC_GOOGLE_CLIENT_ID empty — Google button stays disabled (expected)."
    return 0
  fi

  if ! docker compose --env-file env/dev.env -f compose.yaml ps --status running web 2>/dev/null | grep -q web; then
    echo "web container not running — skip bake check."
    return 0
  fi

  # Important: do NOT use `cmd | head && echo OK` — head exits 0 on empty input
  # and creates false positives.
  if docker compose --env-file env/dev.env -f compose.yaml exec -T web \
    sh -c 'grep -R --include="*.js" -l "apps.googleusercontent.com" /app >/tmp/gsi.hits 2>/dev/null; test -s /tmp/gsi.hits'; then
    echo "WEB_BAKED:OK — Google client id found inside web image JS."
    return 0
  fi

  echo "WEB_BAKED:MISSING — env has NEXT_PUBLIC_GOOGLE_CLIENT_ID but the running"
  echo "web image was built without it. Rebuild web:"
  echo "  ./scripts/apply-dev-env.sh"
  return 1
}
