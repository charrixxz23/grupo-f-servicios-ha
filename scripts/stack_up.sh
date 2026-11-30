#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "$0")/common.sh"
[[ "${1:-}" == --help ]] && { echo 'Uso: bash scripts/stack_up.sh'; exit 0; }
need docker; need openssl; need curl; need sed; [[ -f .env ]] || ensure_env
port="$(api_port)"
docker info >/dev/null 2>&1 || die 'Inicie Docker Desktop y habilite el motor Linux/WSL2.'
"${COMPOSE[@]}" config --quiet
if ! "${COMPOSE[@]}" up -d --build --scale api=1; then
  "${COMPOSE[@]}" logs --no-color --tail=80 db-setup || true
  echo 'si ves Access denied tras cambiar .env: docker compose --project-name semestral-ha down -v (BORRA los datos del proyecto) y vuelve a ejecutar' >&2
  exit 2
fi
setup_ok=0
for i in $(seq 1 120); do
  setup_id="$("${COMPOSE[@]}" ps -aq db-setup | head -n1)"
  if [[ -n "$setup_id" ]]; then
    setup_state="$(docker inspect -f '{{.State.Status}} {{.State.ExitCode}}' "$setup_id" 2>/dev/null || true)"
    if [[ "$setup_state" == 'exited 0' ]]; then setup_ok=1; break; fi
    if [[ "$setup_state" =~ ^exited\ ([1-9][0-9]*)$ || "$setup_state" == dead* ]]; then
      "${COMPOSE[@]}" logs --no-color --tail=80 db-setup || true
      echo 'si ves Access denied tras cambiar .env: docker compose --project-name semestral-ha down -v (BORRA los datos del proyecto) y vuelve a ejecutar' >&2
      exit 2
    fi
  fi
  sleep 2
done
if [[ "$setup_ok" != 1 ]]; then
  "${COMPOSE[@]}" logs --no-color --tail=80 db-setup || true
  echo 'ERROR: db-setup no terminó correctamente en 240 s.' >&2
  echo 'si ves Access denied tras cambiar .env: docker compose --project-name semestral-ha down -v (BORRA los datos del proyecto) y vuelve a ejecutar' >&2
  exit 2
fi
log 'Esperando salud HTTP (hasta cuatro minutos).'
for i in $(seq 1 120); do if curl -fsS "http://127.0.0.1:${port}/health/ready" >/dev/null 2>&1; then break; fi; sleep 2; done
curl -fsS "http://127.0.0.1:${port}/health/ready" || { "${COMPOSE[@]}" ps; "${COMPOSE[@]}" logs --no-color --tail=80 api db-setup; die 'API no quedó lista con MySQL y Redis; revise los logs.'; }
"${COMPOSE[@]}" ps
