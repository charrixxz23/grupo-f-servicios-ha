#!/usr/bin/env bash

pool_setting() {
  local key="$1" default="$2" value="${!1:-}"
  if [[ -z "$value" && -f .env ]]; then value="$(sed -n "s/^${key}=//p" .env | head -n1 | tr -d '\r')"; fi
  value="${value%\"}"; value="${value#\"}"; value="${value%\'}"; value="${value#\'}"
  printf '%s\n' "${value:-$default}"
}

mysql_compose_max_connections() {
  sed -n '/^  mysql1:/,/^  mysql2:/s/.*"--max-connections=\([0-9][0-9]*\)".*/\1/p' docker-compose.yml | head -n1
}

check_mysql_pool_budget() {
  local replicas="$1" force="${2:-no}" workers pool max requested
  workers="$(pool_setting API_WORKERS 1)"; pool="$(pool_setting MYSQL_POOL_LIMIT 12)"; max="$(mysql_compose_max_connections)"
  [[ "$replicas" =~ ^[1-9][0-9]*$ && "$workers" =~ ^[1-9][0-9]*$ && "$pool" =~ ^[1-9][0-9]*$ && "$max" =~ ^[1-9][0-9]*$ ]] || { echo 'ERROR: no se pudo leer réplicas, API_WORKERS, MYSQL_POOL_LIMIT o max_connections numéricos.' >&2; return 2; }
  requested=$((replicas * workers * pool + 10))
  if (( requested > max )); then
    if [[ "$force" == yes ]]; then echo "ADVERTENCIA: conexiones presupuestadas=$requested superan max_connections=$max; se continúa por --force." >&2; return 0; fi
    echo "ERROR: ${replicas} réplicas × API_WORKERS=${workers} × MYSQL_POOL_LIMIT=${pool} + 10 = ${requested}, supera max_connections=${max} en docker-compose.yml. Reduzca workers/pool, ajuste max_connections o repita con --force." >&2
    return 2
  fi
  echo "Conexiones presupuestadas=$requested <= max_connections=$max (${replicas} réplicas × ${workers} workers × pool ${pool} + 10)."
}
