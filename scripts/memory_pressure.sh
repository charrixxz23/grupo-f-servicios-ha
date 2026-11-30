#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "$0")/common.sh"
[[ "${1:-}" == --help ]] && { echo 'Uso: bash scripts/memory_pressure.sh high|oom|redis-high|redis-oom'; exit 0; }
check_only=0
if [[ "${1:-}" == --check ]]; then check_only=1; mode=redis-high; else mode="${1:-}"; fi
[[ "$mode" =~ ^(high|oom|redis-high|redis-oom)$ ]] || die 'Use high, oom, redis-high o redis-oom.'

cg_id=''
nsenter_image="${NSENTER_IMAGE:-alpine:3}"
cg_get() {
  local file="$1" id_full value path
  [[ "$file" =~ ^(memory\.high|memory\.max)$ ]] || return 2
  if value="$(docker exec "$cg_id" cat "/sys/fs/cgroup/$file" 2>/dev/null)"; then printf '%s\n' "$value"; return 0; fi
  id_full="$(docker inspect -f '{{.Id}}' "$cg_id" 2>/dev/null)" || return 1
  for path in "/sys/fs/cgroup/docker/$id_full/$file" "/sys/fs/cgroup/system.slice/docker-$id_full.scope/$file"; do
    if [[ -r "$path" ]]; then cat "$path"; return $?; fi
  done
  docker run --rm --privileged --pid=host -e "HA_CID=$id_full" -e "HA_FILE=$file" --entrypoint sh "$nsenter_image" -ec 'command -v nsenter >/dev/null 2>&1 || apk add --no-cache util-linux >/dev/null; exec nsenter -t 1 -m -- sh -ec '\''for base in "/sys/fs/cgroup/docker/$HA_CID" "/sys/fs/cgroup/system.slice/docker-$HA_CID.scope"; do if [ -r "$base/$HA_FILE" ]; then cat "$base/$HA_FILE"; exit 0; fi; done; exit 1'\''' 2>/dev/null
}
cg_set() {
  local file="$1" value="$2" id_full path observed
  [[ "$file" =~ ^(memory\.high|memory\.max)$ && "$value" =~ ^([0-9]+|max)$ ]] || { echo 'ERROR: archivo/valor cgroup no permitido.' >&2; return 2; }
  # Método A: intento de escritura real y lectura posterior dentro del contenedor.
  if docker exec "$cg_id" sh -c "printf '%s\\n' '$value' > '/sys/fs/cgroup/$file'" 2>/dev/null; then
    observed="$(docker exec "$cg_id" cat "/sys/fs/cgroup/$file" 2>/dev/null || true)"
    if [[ "$observed" == "$value" ]]; then CG_METHOD=A; CG_VALUE="$observed"; return 0; fi
  fi
  id_full="$(docker inspect -f '{{.Id}}' "$cg_id" 2>/dev/null)" || id_full=''
  if [[ -n "$id_full" ]]; then
    # Método B: cgroupfs o systemd cgroup visible desde WSL.
    for path in "/sys/fs/cgroup/docker/$id_full/$file" "/sys/fs/cgroup/system.slice/docker-$id_full.scope/$file"; do
      if [[ -w "$path" ]] && printf '%s\n' "$value" >"$path" 2>/dev/null; then
        observed="$(cat "$path" 2>/dev/null || true)"
        if [[ "$observed" == "$value" ]]; then CG_METHOD=B; CG_VALUE="$observed"; return 0; fi
      fi
    done
    # Método C: nsenter al mount namespace del PID 1 y descubre las rutas.
    if observed="$(docker run --rm --privileged --pid=host -e "HA_CID=$id_full" -e "HA_FILE=$file" -e "HA_VALUE=$value" --entrypoint sh "$nsenter_image" -ec 'command -v nsenter >/dev/null 2>&1 || apk add --no-cache util-linux >/dev/null; exec nsenter -t 1 -m -- sh -ec '\''for base in "/sys/fs/cgroup/docker/$HA_CID" "/sys/fs/cgroup/system.slice/docker-$HA_CID.scope"; do target="$base/$HA_FILE"; if [ -e "$target" ]; then printf "%s\\n" "$HA_VALUE" >"$target" 2>/dev/null || continue; got="$(cat "$target" 2>/dev/null || true)"; [ "$got" = "$HA_VALUE" ] && { printf "%s" "$got"; exit 0; }; fi; done; exit 1'\''' 2>/dev/null)" && [[ "$observed" == "$value" ]]; then CG_METHOD=C; CG_VALUE="$observed"; return 0; fi
  fi
  echo "ERROR: no se pudo fijar $file; NO se midió nada." >&2
  return 2
}

if [[ "$mode" == redis-high || "$mode" == redis-oom ]]; then
  [[ -f .env ]] || die 'Ejecute stack_up.sh primero para generar .env.'
  stamp="$(date +%Y%m%dT%H%M%S)"
  mkdir -p results results/raw
  out="results/memory_pressure_${mode}_${stamp}.csv"
  logf="results/raw/memory_pressure_${mode}_${stamp}.log"
  id=''; cg_id=''
  cleanup_redis() {
    if [[ -n "$cg_id" ]]; then cg_set memory.high max >/dev/null 2>&1 || true; fi
    [[ -z "$id" ]] || docker rm -f "$id" >/dev/null 2>&1 || true
  }
  trap cleanup_redis EXIT
  REDIS_MAXMEMORY=0 "${COMPOSE[@]}" --profile tools up -d --force-recreate redis-pressure
  id="$("${COMPOSE[@]}" --profile tools ps -q redis-pressure)"
  [[ -n "$id" ]] || die 'No se pudo iniciar Redis desechable.'
  cg_id="$id"
  docker inspect -f '{{.Id}}' "$id" >"${logf%.log}_container_id.txt"
  memory_max="$(cg_get memory.max 2>/dev/null || true)"
  [[ "$memory_max" =~ ^[0-9]+$ ]] || { echo 'ERROR: no se pudo leer memory.max; NO se midió nada.' | tee -a "$logf" >&2; exit 2; }
  if [[ "$mode" == redis-high ]]; then
    cg_set memory.high 100663296 || exit 2
    high_limit="$(cg_get memory.high 2>/dev/null || true)"
    [[ "$high_limit" =~ ^[0-9]+$ && "$high_limit" -lt "$memory_max" ]] || { echo 'ERROR: memory.high no es numérico y menor que memory.max; NO se midió nada.' | tee -a "$logf" >&2; exit 2; }
  else
    cg_set memory.high max || exit 2
    high_limit=max
  fi
  echo "VERIFICADO: método=$CG_METHOD; memory.high=$high_limit; memory.max=$memory_max; REDIS_MAXMEMORY=0" | tee -a "$logf"
  if (( check_only )); then echo "--check: método $CG_METHOD puede escribir y leer memory.high; no se ejecutó carga."; exit 0; fi

  printf 'timestamp,fase,repeticion,memory_high,memory_max,memory_current,events_high,events_max,events_oom,events_oom_kill,psi_some_avg10,psi_some_avg60,psi_full_avg10,psi_full_avg60,used_memory,evicted_keys,latency_p99_ms,errores\n' >"$out"
  raw_prefix="results/raw/memory_pressure_${mode}_${stamp}"
  benchmark_p99() {
    local label="$1" rep="$2" raw="${raw_prefix}_${label}_${rep}.csv"
    if ! docker exec "$id" sh -ec 'REDISCLI_AUTH="$REDIS_PASSWORD" redis-benchmark --csv -n 1000 -t ping' >"$raw" 2>&1; then echo NA; return 0; fi
    python3 - "$raw" <<'PYCSV'
import csv, sys
with open(sys.argv[1], newline='', encoding='utf-8', errors='replace') as source:
    rows=list(csv.reader(source))
index=6
for row in rows:
    if row and any(cell.strip('"').lower() == 'p99_latency_ms' for cell in row):
        index=next(i for i,cell in enumerate(row) if cell.strip('"').lower() == 'p99_latency_ms')
        position=rows.index(row)+1
        break
else:
    position=0
for row in rows[position:]:
    if row and len(row)>index:
        print(row[index].strip('"'))
        break
else:
    print('NA')
PYCSV
  }
  sample() {
    local phase="$1" rep="$2" p99="${3:-NA}" current events pressure info event_high event_max event_oom event_oom_kill some10 some60 full10 full60 used evicted errors=0
    current="$(docker exec "$id" cat /sys/fs/cgroup/memory.current 2>/dev/null || echo unavailable)"
    events="$(docker exec "$id" cat /sys/fs/cgroup/memory.events 2>/dev/null || true)"
    event_high="$(awk '$1=="high"{print $2}' <<<"$events")"; event_max="$(awk '$1=="max"{print $2}' <<<"$events")"; event_oom="$(awk '$1=="oom"{print $2}' <<<"$events")"; event_oom_kill="$(awk '$1=="oom_kill"{print $2}' <<<"$events")"
    pressure="$(docker exec "$id" cat /sys/fs/cgroup/memory.pressure 2>/dev/null || true)"
    some10="$(awk '/^some /{for(i=1;i<=NF;i++)if($i~/avg10=/){split($i,a,"=");print a[2]}}' <<<"$pressure")"; some60="$(awk '/^some /{for(i=1;i<=NF;i++)if($i~/avg60=/){split($i,a,"=");print a[2]}}' <<<"$pressure")"
    full10="$(awk '/^full /{for(i=1;i<=NF;i++)if($i~/avg10=/){split($i,a,"=");print a[2]}}' <<<"$pressure")"; full60="$(awk '/^full /{for(i=1;i<=NF;i++)if($i~/avg60=/){split($i,a,"=");print a[2]}}' <<<"$pressure")"
    info="$(docker exec "$id" sh -ec 'REDISCLI_AUTH="$REDIS_PASSWORD" redis-cli INFO memory' 2>/dev/null || true)"
    used="$(awk -F: '/^used_memory:/{print $2}' <<<"$info" | tr -d '\r')"; evicted="$(awk -F: '/^evicted_keys:/{print $2}' <<<"$info" | tr -d '\r')"
    docker exec "$id" sh -ec 'REDISCLI_AUTH="$REDIS_PASSWORD" redis-cli PING >/dev/null' 2>/dev/null || errors=1
    printf '%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s\n' "$(date -Is)" "$phase" "$rep" "$high_limit" "$memory_max" "$current" "${event_high:-NA}" "${event_max:-NA}" "${event_oom:-NA}" "${event_oom_kill:-NA}" "${some10:-NA}" "${some60:-NA}" "${full10:-NA}" "${full60:-NA}" "${used:-NA}" "${evicted:-NA}" "$p99" "$errors" >>"$out"
    printf '%s\n' "$phase rep=$rep memory.current=$current events(high=${event_high:-NA},max=${event_max:-NA},oom=${event_oom:-NA},oom_kill=${event_oom_kill:-NA}) PSI(some10=${some10:-NA},some60=${some60:-NA},full10=${full10:-NA},full60=${full60:-NA}) Redis(used_memory=${used:-NA},evicted_keys=${evicted:-NA}) p99_ms=$p99 errors=$errors" >>"$logf"
  }
  for rep in 1 2 3; do p99="$(benchmark_p99 baseline "$rep")"; sample baseline "$rep" "$p99"; done
  if [[ "$mode" == redis-high ]]; then
    docker exec "$id" sh -ec 'REDISCLI_AUTH="$REDIS_PASSWORD" redis-benchmark -q -n 7000 -r 7000 -d 16384 -t set' >"${raw_prefix}_pressure.txt" 2>&1 & bench=$!
  else
    docker exec "$id" sh -ec 'REDISCLI_AUTH="$REDIS_PASSWORD" redis-benchmark -q -n 100000 -r 100000 -d 65536 -t set' >"${raw_prefix}_pressure.txt" 2>&1 & bench=$!
  fi
  for rep in 1 2 3; do p99="$(benchmark_p99 pressure "$rep")"; sample pressure "$rep" "$p99"; sleep 1; done
  while kill -0 "$bench" 2>/dev/null; do sample during monitor NA; sleep 1; done
  wait "$bench" || true
  sample after 1 NA
  if [[ "$mode" == redis-oom ]]; then
    docker inspect -f '{{.State.OOMKilled}}' "$id" | tee -a "$logf"
    if ! docker run --rm --privileged --pid=host "$nsenter_image" sh -ec 'command -v nsenter >/dev/null 2>&1 || apk add --no-cache util-linux >/dev/null; nsenter -t 1 -m -- dmesg | grep -iE "oom|killed process" | tail -20' >>"$logf" 2>&1; then echo 'No fue posible leer dmesg con nsenter; WSL/kernel restringió el acceso.' | tee -a "$logf"; fi
  fi
  echo "CSV=$out; logs crudos en $raw_prefix_*; resumen=$logf"
  exit 0
fi

case "$mode" in
  high)
    [[ -f .env ]] || die 'Ejecute stack_up.sh primero.'
    name="semestral-ha-pressure-$(date +%s)"; stamp="$(date +%Y%m%dT%H%M%S)"; out="results/pressure_high_${stamp}.csv"; mkdir -p results/raw
    echo 'timestamp,health_latency_s,memory_high,memory_current,memory_pressure,memory_events' >"$out"
    echo 'Presión aislada: contenedor descartable 128 MiB max / 48 MiB high (reservation). Se ejecuta carga API concurrente de 20 s.'
    docker run -d --network none --name "$name" --memory 128m --memory-swap 128m --memory-reservation 48m --cpus 0.5 --pids-limit 32 polinux/stress-ng:latest --vm 1 --vm-bytes 72M --vm-keep --timeout 20s --metrics-brief >/dev/null
    high_limit="$(docker exec "$name" cat /sys/fs/cgroup/memory.high 2>/dev/null || echo unavailable)"
    echo "memory.high efectivo en contenedor descartable: $high_limit (reserva Docker: 48 MiB)."
    DURATION=20s CONCURRENCY=25 REPLICAS=3 RESULT_NAME="pressure_high_${stamp}" "${COMPOSE[@]}" --profile tools run --rm -e DURATION -e CONCURRENCY -e REPLICAS -e RESULT_NAME loadgen node /work/load.mjs & loader=$!
    while kill -0 "$loader" 2>/dev/null; do
      psi="$(docker exec "$name" sh -ec 'tr "\\n" ";" </sys/fs/cgroup/memory.pressure 2>/dev/null || echo unavailable' 2>/dev/null || echo finished)"
      events="$(docker exec "$name" sh -ec 'tr "\\n" ";" </sys/fs/cgroup/memory.events 2>/dev/null || echo unavailable' 2>/dev/null || echo finished)"
      current="$(docker exec "$name" cat /sys/fs/cgroup/memory.current 2>/dev/null || echo finished)"
      latency="$(curl -sS -o /dev/null -w '%{time_total}' --max-time 3 "http://127.0.0.1:$(api_port)/health" 2>/dev/null || echo timeout)"
      printf '%s,%s,%s,%s,"%s","%s"\n' "$(date -Is)" "$latency" "$high_limit" "$current" "$psi" "$events" >>"$out"; sleep 1
    done
    wait "$loader"; docker logs "$name" 2>&1 | tail -30; docker rm -f "$name" >/dev/null 2>&1 || true
    echo "presión y latencia registradas en $out; p99 de carga en results/raw/pressure_high_${stamp}.json" ;;
  oom)
    name="semestral-ha-oom-$(date +%s)"; mkdir -p results; out="results/oom_${name}.log"; echo 'OOM aislado en contenedor desechable de 96 MiB (nunca la BD).'
    docker run -d --network none --name "$name" --memory 96m --memory-swap 96m --pids-limit 32 polinux/stress-ng:latest --vm 1 --vm-bytes 256M --vm-keep --timeout 15s --metrics-brief >/dev/null
    while [[ "$(docker inspect -f '{{.State.Running}}' "$name" 2>/dev/null || echo false)" == true ]]; do
      docker exec "$name" sh -ec 'cat /sys/fs/cgroup/memory.events' >>"$out" 2>/dev/null || true; sleep 0.5
    done
    docker inspect --format 'OOMKilled={{.State.OOMKilled}} ExitCode={{.State.ExitCode}}' "$name" | tee -a "$out"
    docker logs "$name" 2>&1 | tail -50 | tee -a "$out"; docker rm "$name" >/dev/null
    if dmesg -T >/dev/null 2>&1; then dmesg -T | tail -30 >>"$out"; else echo 'dmesg unavailable from WSL/Docker Desktop terminal' >>"$out"; fi
    echo "Evidencia guardada en $out" ;;
esac
