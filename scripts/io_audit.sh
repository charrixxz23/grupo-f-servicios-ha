#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "$0")/common.sh"
[[ "${1:-}" == --help ]] && { echo 'Uso: bash scripts/io_audit.sh [repeticiones_assets=5] | --escritura'; exit 0; }
if [[ "${1:-}" == --escritura ]]; then
  need docker; need curl; need awk
  docker info >/dev/null 2>&1 || die 'Docker no está disponible.'
  mkdir -p results
  stamp="$(date +%Y%m%dT%H%M%S)"
  out="results/io_audit_write_${stamp}.log"
  url="http://127.0.0.1:$(api_port)/api/records"
  services=(mysql1 mysql2 mysql3 redis-primary redis-replica1)
  declare -A ids before
  delta() { if [[ "$1" =~ ^[0-9]+$ && "$2" =~ ^[0-9]+$ ]]; then echo $(( $1 - $2 )); else echo NA; fi; }
  # /proc/1/io exige el mismo UID o CAP_SYS_PTRACE; Docker quita esa capacidad, así que root en `docker exec`
  # puede recibir "Permission denied" sobre mysqld/redis. Se intenta: (1) exec normal, (2) exec con el UID del PID 1,
  # (3) lectura desde el PID real del host con un contenedor privilegiado desechable.
  read_proc_io() {
    local cid="$1" out uid hostpid
    if out="$(docker exec "$cid" sh -ec 'cat /proc/1/io' 2>/dev/null)"; then printf '%s\n' "$out"; return 0; fi
    uid="$(docker exec "$cid" sh -ec 'awk "/^Uid:/{print \$2}" /proc/1/status' 2>/dev/null || true)"
    if [[ "$uid" =~ ^[0-9]+$ ]] && out="$(docker exec -u "$uid" "$cid" sh -ec 'cat /proc/1/io' 2>/dev/null)"; then printf '%s\n' "$out"; return 0; fi
    hostpid="$(docker inspect -f '{{.State.Pid}}' "$cid" 2>/dev/null || true)"
    [[ "$hostpid" =~ ^[0-9]+$ && "$hostpid" -gt 0 ]] || return 1
    docker run --rm --privileged --pid=host --entrypoint sh "${NSENTER_IMAGE:-alpine:3}" -ec "cat /proc/$hostpid/io"
  }
  snapshot() {
    local service="$1" id proc stat proc_read proc_write io_read io_write
    id="${ids[$service]}"
    proc="$(read_proc_io "$id")" || { echo "ERROR: no se pudo leer /proc/1/io en $service." >&2; return 2; }
    # io.stat es opcional: el controlador io puede no estar habilitado en el cgroup del contenedor (Docker Desktop).
    stat="$(docker exec "$id" sh -ec 'cat /sys/fs/cgroup/io.stat' 2>/dev/null || true)"
    proc_read="$(awk '$1=="read_bytes:"{print $2}' <<<"$proc")"
    proc_write="$(awk '$1=="write_bytes:"{print $2}' <<<"$proc")"
    io_read="$(awk '{for(i=2;i<=NF;i++)if($i~/^rbytes=/){split($i,a,"=");sum+=a[2];found=1}}END{if(found)print sum}' <<<"$stat")"
    io_write="$(awk '{for(i=2;i<=NF;i++)if($i~/^wbytes=/){split($i,a,"=");sum+=a[2];found=1}}END{if(found)print sum}' <<<"$stat")"
    [[ "$proc_read" =~ ^[0-9]+$ && "$proc_write" =~ ^[0-9]+$ ]] || { echo "ERROR: contadores de /proc/1/io incompletos en $service; no se calcula delta." >&2; return 2; }
    [[ "$io_read" =~ ^[0-9]+$ ]] || io_read=NA
    [[ "$io_write" =~ ^[0-9]+$ ]] || io_write=NA
    printf '%s\t%s\t%s\t%s\n' "$proc_read" "$proc_write" "$io_read" "$io_write"
  }
  {
    echo "=== Auditoría de escritura por contenedor, $stamp ==="
    echo 'Las cifras son bytes leídos de /proc/1/io y cgroup io.stat; no son atribución física del disco.'
    echo 'Resolviendo contenedores activos...'
    for service in "${services[@]}"; do
      ids["$service"]="$("${COMPOSE[@]}" ps -q "$service" | head -n1)"
      [[ -n "${ids[$service]}" ]] || { echo "ERROR: falta contenedor activo $service."; exit 2; }
      before["$service"]="$(snapshot "$service")" || exit 2
      read -r br bw bir biw <<<"${before[$service]}"
      printf '%s antes: PID1 read_bytes=%s write_bytes=%s; cgroup rbytes=%s wbytes=%s\n' "$service" "$br" "$bw" "$bir" "$biw"
    done
    echo 'Enviando 2000 POST secuenciales al balanceador...'
    ok=0; failed=0; started="$(date +%s)"
    for i in $(seq 1 2000); do
      code="$(curl -sS --max-time 5 -o /dev/null -w '%{http_code}' -H 'content-type: application/json' -d "{\"id\":\"ioaudit-${stamp}-${i}\",\"value\":\"io-audit-write\"}" "$url" 2>/dev/null || true)"
      if [[ "$code" =~ ^2[0-9][0-9]$ ]]; then ok=$((ok+1)); else failed=$((failed+1)); fi
    done
    elapsed=$(( $(date +%s) - started ))
    echo "POST total=2000 exitosos=$ok fallidos=$failed duracion_s=$elapsed"
    for service in "${services[@]}"; do
      after="$(snapshot "$service")" || exit 2
      read -r br bw bir biw <<<"${before[$service]}"
      read -r ar aw air aiw <<<"$after"
      printf '%s después: PID1 read_bytes=%s write_bytes=%s; cgroup rbytes=%s wbytes=%s\n' "$service" "$ar" "$aw" "$air" "$aiw"
      printf '%s deltas_bytes: PID1 read=%s write=%s; cgroup read=%s write=%s\n' "$service" "$((ar-br))" "$((aw-bw))" "$(delta "$air" "$bir")" "$(delta "$aiw" "$biw")"
      [[ "$air" == NA ]] && echo "$service: cgroup io.stat no disponible (controlador io no habilitado); solo se usan los contadores de /proc/1/io."
    done
    echo "Log=$out"
    (( failed == 0 )) || exit 2
  } 2>&1 | tee "$out"
  exit "${PIPESTATUS[0]}"
fi
reps="${1:-5}"; [[ "$reps" =~ ^[1-9][0-9]*$ ]] || die 'Indique repeticiones positivas.'
mkdir -p results
out="results/io_audit_$(date +%Y%m%dT%H%M%S).log"
{
  echo '=== lsblk ==='; lsblk 2>&1 || true
  echo '=== mount ext4/9p/overlay ==='; mount | grep -E 'ext4|9p|overlay' || true
  echo '=== df -hT ==='; df -hT
  echo '=== df -i ==='; df -i
  echo '=== free -h ==='; free -h
  echo '=== schedulers de bloque ==='
  for scheduler in /sys/block/*/queue/scheduler; do [[ -r "$scheduler" ]] && printf '%s: %s\n' "$scheduler" "$(cat "$scheduler")"; done
  echo '=== volúmenes del proyecto ==='; docker volume ls --filter name=semestral-ha
  while IFS= read -r volume; do [[ -n "$volume" ]] || continue; echo "--- inspect $volume ---"; docker volume inspect "$volume"; done < <(docker volume ls -q --filter name=semestral-ha)
  echo '=== page cache antes ==='; awk '/^Cached:/{print}' /proc/meminfo
  for ((i=1; i<=reps; i++)); do curl -fsS --output /dev/null http://127.0.0.1:8081/ && echo "assets lectura $i: HTTP 200" || echo "assets lectura $i: error HTTP"; done
  echo '=== page cache después ==='; awk '/^Cached:/{print}' /proc/meminfo
  echo '=== limitación ==='; echo 'Las lecturas son valores del host WSL, no atribución exclusiva a un volumen Docker.'
} 2>&1 | tee "$out"
echo "Evidencia guardada en $out"
