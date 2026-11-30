#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "$0")/common.sh"
[[ "${1:-}" == --help ]] && { echo 'Uso: bash scripts/io_audit.sh [repeticiones_assets=5]'; exit 0; }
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
