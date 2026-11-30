#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$ROOT"
mkdir -p results/logs
LOG_PATH="results/logs/$(basename -- "${BASH_SOURCE[1]:-run}" .sh)_$(date +%Y%m%dT%H%M%S).log"
exec > >(tee -a "$LOG_PATH") 2>&1
COMPOSE=(docker compose --project-name semestral-ha --env-file .env -f docker-compose.yml)
log() { printf '[%s] %s\n' "$(date -Is)" "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "Falta dependencia: $1"; }
api_port() {
  local port="${API_PORT:-}"
  if [[ -z "$port" && -f .env ]]; then port="$(sed -n 's/^API_PORT=//p' .env | head -n1)"; fi
  printf '%s\n' "${port:-8082}"
}
ensure_env() {
  if [[ ! -f .env ]]; then
    umask 077; cp .env.example .env
    for key in MYSQL_ROOT_PASSWORD MYSQL_APP_PASSWORD REDIS_PASSWORD; do
      value="$(openssl rand -hex 24)"; sed -i "s/^${key}=.*/${key}=${value}/" .env
    done
    chmod 600 .env; log 'Creado .env con secretos aleatorios; no se imprime ningún secreto.'
  fi
}
parse_p99_wrk() {
  local input="$1"
  awk '
    /^[[:space:]]*99%[[:space:]]/ {
      for (i=1; i<=NF; i++) if ($i ~ /^[0-9]+([.][0-9]+)?(us|ms|s)$/) {
        token=$i; if (token ~ /us$/) unit="us"; else if (token ~ /ms$/) unit="ms"; else unit="s"; number=substr(token, 1, length(token)-length(unit));
        if (unit=="us") number/=1000; else if (unit=="s") number*=1000;
        printf "%.6f\n", number; exit
      }
    }
  ' "$input" | sed 's/\(\.[0-9]*[1-9]\)0*$/\1/; s/\.0*$//'
}
parse_p99_hey() {
  local input="$1"
  awk '/^[[:space:]]*99%[[:space:]]+in[[:space:]]+[0-9]+([.][0-9]+)?[[:space:]]+secs/ { printf "%.6f\n", $3 * 1000; exit }' "$input" | sed 's/\(\.[0-9]*[1-9]\)0*$/\1/; s/\.0*$//'
}
parse_p99_redis_csv() {
  local input="$1"
  awk -F, '
    function clean(value) { gsub(/^"|"$/, "", value); gsub(/^[[:space:]]+|[[:space:]]+$/, "", value); return value }
    NR==1 {
      for (i=1; i<=NF; i++) if (tolower(clean($i))=="p99_latency_ms") colnum=i
      if (!colnum) colnum=7
      if (tolower(clean($(colnum)))=="p99_latency_ms") next
    }
    colnum && NF>=colnum { value=clean($(colnum)); if (value ~ /^[0-9]+([.][0-9]+)?$/) { print value; exit } }
  ' "$input"
}
