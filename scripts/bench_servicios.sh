#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "$0")/common.sh"
[[ "${1:-}" == --help ]] && { echo 'Uso: bash scripts/bench_servicios.sh [limits|nolimits] [repeticiones=3] [duración=30s] [concurrencia=25]'; exit 0; }
mode="${1:-limits}"; reps="${2:-3}"; duration="${3:-30s}"; concurrency="${4:-25}"
[[ "$mode" =~ ^(limits|nolimits)$ && "$reps" =~ ^[1-9][0-9]*$ ]] || die 'Modo inválido o repeticiones inválidas (mínimo 3).'
[[ "$reps" -ge 3 ]] || die 'Se requieren al menos 3 repeticiones.'
compose=(-f docker-compose.yml)
[[ "$mode" == limits ]] || compose+=(-f docker-compose.nolimits.yml)
dc=(docker compose --project-name semestral-ha --env-file .env "${compose[@]}")
mkdir -p results/raw results
summary="results/summary_servicios.csv"
detail="results/raw/bench_servicios_detail.csv"
[[ -f "$detail" ]] || echo 'modo,servicio,repeticion,rps,p99_ms,cached_before_kb,cached_after_kb,archivo' >"$detail"
"${dc[@]}" up -d --scale api=3 api lb assets redis-primary redis-replica1 redis-replica2 sentinel1 sentinel2 sentinel3 mysql1 mysql2 mysql3 db-setup
cache_kb() { awk '/^Cached:/{print $2}' /proc/meminfo; }
for rep in $(seq 1 "$reps"); do
  stamp="$(date +%Y%m%dT%H%M%S)"
  name="${mode}_${stamp}_${rep}"
  api_file="results/raw/${name}_api.log"
  if command -v wrk >/dev/null 2>&1; then wrk -t2 -c"$concurrency" -d"$duration" "http://127.0.0.1:$(api_port)/api/status" >"$api_file"; rps="$(awk '/Requests\/sec:/{print $2}' "$api_file")"; p99="$(awk '/99%/{print $2}' "$api_file" | tail -n1 | sed 's/ms//')"
  elif command -v hey >/dev/null 2>&1; then hey -z "$duration" -c "$concurrency" "http://127.0.0.1:$(api_port)/api/status" >"$api_file"; rps="$(awk '/Requests per second:/{print $4}' "$api_file")"; p99="$(awk '/99%/{print $2}' "$api_file" | sed 's/[^0-9.]//g')"
  else DURATION="$duration" CONCURRENCY="$concurrency" REPLICAS=3 RESULT_NAME="$name" "${dc[@]}" --profile tools run --rm -e DURATION -e CONCURRENCY -e REPLICAS -e RESULT_NAME loadgen node /work/load.mjs >"$api_file" 2>&1; rps="$(sed -n 's/.*"requestsPerSecond"[[:space:]]*:[[:space:]]*\([0-9.]*\).*/\1/p' "$api_file" | tail -n1)"; p99="$(sed -n 's/.*"p99Ms"[[:space:]]*:[[:space:]]*\([0-9.]*\).*/\1/p' "$api_file" | tail -n1)"; fi
  echo "$mode,api,$rep,${rps:-NA},${p99:-NA},,,${api_file}" >>"$detail"
  redis_file="results/raw/${name}_redis.log"
  "${dc[@]}" exec -T redis-primary sh -ec 'redis-benchmark -a "$REDIS_PASSWORD" -n 10000 -t set,get' >"$redis_file" 2>&1
  redis_rps="$(awk '/requests per second/{print $1; exit}' "$redis_file")"; redis_p99="$(awk '/99.00%/{print $3; exit}' "$redis_file")"
  echo "$mode,redis,$rep,${redis_rps:-NA},${redis_p99:-NA},,,${redis_file}" >>"$detail"
  before="$(cache_kb)"; asset_file="results/raw/${name}_assets.log"
  if command -v wrk >/dev/null 2>&1; then wrk -t2 -c"$concurrency" -d"$duration" http://127.0.0.1:8081/ >"$asset_file"; asset_rps="$(awk '/Requests\/sec:/{print $2}' "$asset_file")"; asset_p99="$(awk '/99%/{print $2}' "$asset_file" | tail -n1 | sed 's/ms//')"
  elif command -v hey >/dev/null 2>&1; then hey -z "$duration" -c "$concurrency" http://127.0.0.1:8081/ >"$asset_file"; asset_rps="$(awk '/Requests per second:/{print $4}' "$asset_file")"; asset_p99="$(awk '/99%/{print $2}' "$asset_file" | sed 's/[^0-9.]//g')"
  else curl -fsS --output /dev/null --write-out 'http_code=%{http_code} time_total=%{time_total}\n' http://127.0.0.1:8081/ >"$asset_file"; asset_rps=NA; asset_p99=NA; fi
  after="$(cache_kb)"; echo "$mode,assets,$rep,${asset_rps:-NA},${asset_p99:-NA},${before:-NA},${after:-NA},${asset_file}" >>"$detail"
done
python3 - "$detail" "$summary" <<'PY'
import csv, statistics, sys
groups = {}
with open(sys.argv[1], newline='', encoding='utf-8') as source:
    for row in csv.DictReader(source):
        if row['modo'] not in ('limits', 'nolimits'):
            continue
        groups.setdefault((row['modo'], row['servicio']), []).append(row)
with open(sys.argv[2], 'w', newline='', encoding='utf-8') as output:
    fields = ['modo', 'servicio', 'repeticiones', 'rps_promedio', 'p99_ms_promedio', 'cached_antes_kb_promedio', 'cached_despues_kb_promedio']
    writer = csv.DictWriter(output, fieldnames=fields); writer.writeheader()
    for (mode, service), rows in sorted(groups.items()):
        def mean(field):
            values = [float(row[field]) for row in rows if row[field] not in ('', 'NA')]
            return round(statistics.mean(values), 3) if values else 'NA'
        writer.writerow({'modo': mode, 'servicio': service, 'repeticiones': len(rows), 'rps_promedio': mean('rps'), 'p99_ms_promedio': mean('p99_ms'), 'cached_antes_kb_promedio': mean('cached_before_kb'), 'cached_despues_kb_promedio': mean('cached_after_kb')})
PY
echo "Resumen acumulado: $summary (API usa fallback load.mjs si wrk/hey no están; Redis usa redis-benchmark)."
