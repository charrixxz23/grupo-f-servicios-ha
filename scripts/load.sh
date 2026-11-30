#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "$0")/common.sh"
[[ "${1:-}" == --help ]] && { echo 'Uso: bash scripts/load.sh [1|2|3] [repeticiones=3] [duración=30s] [concurrencia=25]'; exit 0; }
n="${1:-3}"; reps="${2:-3}"; duration="${3:-30s}"; concurrency="${4:-25}"
[[ "$n" =~ ^[123]$ && "$reps" =~ ^[1-9][0-9]*$ ]] || die 'Parámetros inválidos.'
need python3
"${COMPOSE[@]}" up -d --scale "api=$n" api lb
loader=''; sampler=''
cleanup() { local status=$?; trap - EXIT INT TERM; [[ -z "$sampler" ]] || { kill "$sampler" 2>/dev/null || true; wait "$sampler" 2>/dev/null || true; }; [[ -z "$loader" ]] || { kill "$loader" 2>/dev/null || true; wait "$loader" 2>/dev/null || true; }; exit "$status"; }
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir -p results/raw
for rep in $(seq 1 "$reps"); do
  name="scale${n}_rep${rep}_$(date +%Y%m%dT%H%M%S)"
  log "Carga $rep/$reps; $n réplicas; $duration; concurrencia $concurrency."
  resources="results/raw/${name}_resources.csv"; echo 'timestamp,container,cpu_percent,memory_usage,pids,processes,threads_pid1' >"$resources"
  if command -v iostat >/dev/null 2>&1; then iostat -dx 1 >"results/raw/${name}_iostat.log" & io_pid=$!; else echo 'PENDIENTE: instalar sysstat para iostat.' >"results/raw/${name}_iostat.log"; io_pid=''; fi
  if command -v pidstat >/dev/null 2>&1; then pidstat -d 1 >"results/raw/${name}_pidstat.log" & pid_pid=$!; else echo 'PENDIENTE: instalar sysstat para pidstat.' >"results/raw/${name}_pidstat.log"; pid_pid=''; fi
  cgroups="results/raw/${name}_cgroups.csv"; echo 'timestamp,container,nr_throttled,throttled_usec,memory.current,pids.current,threads_pid1,top_h' >"$cgroups"
  DURATION="$duration" CONCURRENCY="$concurrency" REPLICAS="$n" RESULT_NAME="$name" "${COMPOSE[@]}" --profile tools run --rm -e DURATION -e CONCURRENCY -e REPLICAS -e RESULT_NAME loadgen node /work/load.mjs >"results/logs/${name}.log" 2>&1 & loader=$!
  (
    while kill -0 "$loader" 2>/dev/null; do
      while IFS= read -r id; do
        [[ -n "$id" ]] || continue
        stats="$(docker stats --no-stream --format '{{.Name}},{{.CPUPerc}},{{.MemUsage}},{{.PIDs}}' "$id" 2>/dev/null || true)"
        [[ -n "$stats" ]] || continue
        tasks="$(docker exec "$id" sh -ec 'printf "%s," "$(find /proc -maxdepth 1 -type d -name "[0-9]*" | wc -l)"; ls /proc/1/task 2>/dev/null | wc -l' 2>/dev/null | tr -d '\n' || true)"
        printf '%s,%s,%s\n' "$(date -Is)" "$stats" "$tasks" >>"$resources"
        service="$(docker inspect --format '{{index .Config.Labels "com.docker.compose.service"}}' "$id" 2>/dev/null || echo unknown)"
        metrics="$(docker exec "$id" sh -ec 'printf "%s," "$(awk "\$1==\"nr_throttled\"{print \$2}" /sys/fs/cgroup/cpu.stat 2>/dev/null)"; printf "%s," "$(awk "\$1==\"throttled_usec\"{print \$2}" /sys/fs/cgroup/cpu.stat 2>/dev/null)"; printf "%s," "$(cat /sys/fs/cgroup/memory.current 2>/dev/null)"; printf "%s," "$(cat /sys/fs/cgroup/pids.current 2>/dev/null)"; printf "%s," "$(ls /proc/1/task 2>/dev/null | wc -l)"; top -H -b -n 1 2>/dev/null | head -5 | tr "\\n" ";" || echo unavailable' 2>/dev/null || echo 'NA,NA,NA,NA,NA,NA')"
        printf '%s,%s,%s\n' "$(date -Is)" "$service" "$metrics" >>"$cgroups"
      done < <("${COMPOSE[@]}" ps -q)
      sleep 1
    done
  ) & sampler=$!
  wait "$loader"
  kill "$sampler" 2>/dev/null || true; wait "$sampler" 2>/dev/null || true
  [[ -z "${io_pid:-}" ]] || { kill "$io_pid" 2>/dev/null || true; wait "$io_pid" 2>/dev/null || true; }
  [[ -z "${pid_pid:-}" ]] || { kill "$pid_pid" 2>/dev/null || true; wait "$pid_pid" 2>/dev/null || true; }
  loader=''; sampler=''
  cat "results/logs/${name}.log"
done
python3 scripts/summarize.py all
