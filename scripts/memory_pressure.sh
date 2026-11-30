#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "$0")/common.sh"
[[ "${1:-}" == --help ]] && { echo 'Uso: bash scripts/memory_pressure.sh high|oom|redis-high|redis-oom'; exit 0; }
mode="${1:-}"; [[ "$mode" =~ ^(high|oom|redis-high|redis-oom)$ ]] || die 'Use high, oom, redis-high o redis-oom.'
if [[ "$mode" == redis-high || "$mode" == redis-oom ]]; then
  [[ -f .env ]] || die 'Ejecute stack_up.sh primero para generar .env.'
  stamp="$(date +%Y%m%dT%H%M%S)"
  mkdir -p results
  out="results/pressure_${mode}_${stamp}.csv"
  logf="results/pressure_${mode}_${stamp}.log"
  id=''
  cleanup_redis() { [[ -z "$id" ]] || docker rm -f "$id" >/dev/null 2>&1 || true; }
  trap cleanup_redis EXIT
  "${COMPOSE[@]}" --profile tools up -d redis-pressure
  id="$("${COMPOSE[@]}" --profile tools ps -q redis-pressure)"
  [[ -n "$id" ]] || die 'No se pudo iniciar Redis desechable.'
  printf 'timestamp,memory_high,memory_current,memory_events,memory_pressure,latency_p99_ms,errores\n' >"$out"
  high='max'
  if docker exec "$id" sh -ec 'test -w /sys/fs/cgroup/memory.high' 2>/dev/null; then
    docker exec "$id" sh -ec 'echo 100663296 > /sys/fs/cgroup/memory.high'
    high="$(docker exec "$id" cat /sys/fs/cgroup/memory.high)"
  else
    echo 'No se puede escribir memory.high en el cgroup del contenedor.' | tee -a "$logf"
    if command -v systemd-run >/dev/null 2>&1 && systemctl is-system-running >/dev/null 2>&1; then
      echo 'systemd-run detectado; el contenedor activo no se puede mover de cgroup sin recrearlo. Prueba detenida.' | tee -a "$logf"
    else
      echo 'systemd no disponible; cgroup-parent requiere recrear el contenedor bajo un padre del host. Prueba detenida.' | tee -a "$logf"
    fi
  fi
  if [[ "$mode" == redis-high && ( "$high" == max || ! "$high" =~ ^[0-9]+$ || "$high" -ge 134217728 ) ]]; then
    echo "ERROR: memory.high efectivo=$high; se requiere un valor menor que memory.max=134217728. No se declara éxito." | tee -a "$logf" >&2
    exit 2
  fi
  if [[ "$mode" == redis-high ]]; then
    docker exec "$id" sh -ec 'redis-benchmark -a "$REDIS_PASSWORD" -n 1000000 -r 1000000 -d 8192 -t set,get -q' >"${logf}.benchmark" 2>&1 & bench=$!
  else
    docker exec "$id" sh -ec 'i=0; value="$(head -c 65536 /dev/zero | tr "\\000" x)"; while [ "$i" -lt 100000 ]; do redis-cli -a "$REDIS_PASSWORD" SET "oom:$i" "$value" >/dev/null 2>&1 || true; i=$((i+1)); done' >"${logf}.benchmark" 2>&1 & bench=$!
  fi
  errors=0
  while kill -0 "$bench" 2>/dev/null; do
    high="$(docker exec "$id" cat /sys/fs/cgroup/memory.high 2>/dev/null || echo unavailable)"
    current="$(docker exec "$id" cat /sys/fs/cgroup/memory.current 2>/dev/null || echo stopped)"
    events="$(docker exec "$id" sh -c 'tr "\\n" ";" </sys/fs/cgroup/memory.events' 2>/dev/null || echo stopped)"
    psi="$(docker exec "$id" sh -c 'tr "\\n" ";" </sys/fs/cgroup/memory.pressure' 2>/dev/null || echo stopped)"
    latency="$(docker exec "$id" sh -ec 'redis-benchmark -a "$REDIS_PASSWORD" -n 200 -t ping 2>/dev/null' | sed -n 's/^99.00% <= \([0-9.]*\).*/\1/p' | tail -n1 || true)"
    [[ -n "$latency" ]] || latency=unavailable
    docker exec "$id" sh -ec 'redis-cli -a "$REDIS_PASSWORD" PING >/dev/null' 2>/dev/null || errors=$((errors+1))
    printf '%s,%s,%s,"%s","%s",%s,%s\n' "$(date -Is)" "$high" "$current" "$events" "$psi" "$latency" "$errors" >>"$out"
    sleep 1
  done
  wait "$bench" || true
  if [[ "$mode" == redis-oom ]]; then
    docker inspect --format 'OOMKilled={{.State.OOMKilled}} ExitCode={{.State.ExitCode}}' "$id" | tee -a "$logf"
    docker exec "$id" cat /sys/fs/cgroup/memory.events >>"$logf" 2>&1 || echo 'memory.events no disponible tras finalizar Redis.' >>"$logf"
    if dmesg -T >/dev/null 2>&1; then dmesg -T | grep -Ei 'memory cgroup|oom|constraint' | tail -30 >>"$logf" || true; else echo 'dmesg restringido/no disponible en WSL; no se pudo leer el registro del kernel.' >>"$logf"; fi
  fi
  echo "CSV=$out; log=$logf; revise la evidencia antes de aceptar el criterio."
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
