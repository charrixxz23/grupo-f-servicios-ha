#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "$0")/common.sh"

runs=1
yes=0
while (($#)); do
  case "$1" in
    --runs) (($# >= 2)) || die '--runs requiere un entero'; runs="$2"; shift 2 ;;
    --yes) yes=1; shift ;;
    --help) echo 'Uso: bash scripts/test_clean_start.sh [--runs N] [--yes]'; exit 0 ;;
    *) die "Opción desconocida: $1" ;;
  esac
done
[[ "$runs" =~ ^[1-9][0-9]*$ ]] || die '--runs debe ser un entero mayor que cero'
if (( yes == 0 )); then
  echo 'ATENCIÓN: docker compose down -v BORRA los volúmenes de datos del proyecto semestral-ha.' >&2
  read -r -p 'Escriba BORRAR para continuar: ' answer
  [[ "$answer" == BORRAR ]] || die 'Prueba cancelada; no se borraron volúmenes.'
fi
need docker
docker info >/dev/null 2>&1 || die 'Docker no está disponible.'
failed=0
for ((run=1; run<=runs; run++)); do
  log "Arranque limpio $run/$runs"
  if ! "${COMPOSE[@]}" down -v; then
    echo "FAIL run=$run etapa=down"; failed=1; continue
  fi
  if ! bash scripts/stack_up.sh; then
    echo "FAIL run=$run etapa=stack_up"; failed=1; continue
  fi
  if ! bash scripts/verify_ha.sh; then
    echo "FAIL run=$run etapa=verify_ha"; failed=1; continue
  fi
  echo "PASS run=$run arranque_limpio_y_verify_ha"
done
(( failed == 0 )) || exit 1
