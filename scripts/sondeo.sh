#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "$0")/common.sh"
[[ "${1:-}" == --help ]] && { echo 'Uso: bash scripts/sondeo.sh [seg=60] [intervalo=0.2] [ruta=/health/ready] [--ok-codes 200,404] [--scenario nombre]'; exit 0; }
duration="${1:-60}"; interval="${2:-0.2}"; path="${3:-/health/ready}"
shift "$(( $# < 3 ? $# : 3 ))"
ok_codes=200; scenario=sondeo
while (($#)); do
  case "$1" in
    --ok-codes) [[ $# -ge 2 ]] || die 'Falta lista de códigos tras --ok-codes.'; ok_codes="$2"; shift 2 ;;
    --scenario) [[ $# -ge 2 ]] || die 'Falta nombre tras --scenario.'; scenario="$2"; shift 2 ;;
    *) die "Opción desconocida: $1" ;;
  esac
done
[[ "$duration" =~ ^[1-9][0-9]*$ && "$interval" =~ ^[0-9]+([.][0-9]+)?$ ]] || die 'Use duración entera positiva e intervalo numérico positivo.'
[[ "$path" == /* && "$path" != *[[:space:]]* ]] || die 'La ruta debe comenzar con / y no contener espacios.'
[[ "$ok_codes" =~ ^[0-9]{3}(,[0-9]{3})*$ && "$scenario" =~ ^[A-Za-z0-9_-]+$ ]] || die 'Códigos HTTP o nombre de escenario inválidos.'
awk -v interval="$interval" 'BEGIN { exit !(interval > 0) }' || die 'El intervalo debe ser mayor que cero.'
is_ok() { local code="$1" item; IFS=, read -r -a items <<<"$ok_codes"; for item in "${items[@]}"; do [[ "$code" == "$item" ]] && return 0; done; return 1; }
port="$(api_port)"; mkdir -p results; out="results/sondeo_${scenario}_$(date +%Y%m%dT%H%M%S).csv"
echo 'timestamp,status,latency_ms,replica,ok,success_streak' > "$out"; end=$((SECONDS+duration)); errors=0; errors5xx=0; errors000=0; total=0; ok=0; streak=0; first_failure_ms=NA; recovery_ms=NA; mttr_ms=NA
while (( SECONDS < end )); do
  total=$((total+1)); start="$(date +%s%N)"; response="$(curl -sS --max-time 3 -w $'\n%{http_code}' "http://127.0.0.1:${port}${path}" 2>/dev/null || true)"
  code="${response##*$'\n'}"; body="${response%$'\n'*}"; finish="$(date +%s%N)"; ms=$(( (finish-start)/1000000 )); replica="$(printf '%s' "$body" | sed -n 's/.*"replica":"\([^"]*\)".*/\1/p')"
  if is_ok "$code"; then
    ok=$((ok+1)); streak=$((streak+1))
    if [[ "$first_failure_ms" != NA && "$recovery_ms" == NA && "$streak" -ge 3 ]]; then recovery_ms="$(date +%s%3N)"; mttr_ms=$((recovery_ms-first_failure_ms)); fi
  else
    errors=$((errors+1)); streak=0
    [[ "$first_failure_ms" != NA ]] || first_failure_ms="$(date +%s%3N)"
  fi
  [[ "$code" =~ ^5[0-9][0-9]$ ]] && errors5xx=$((errors5xx+1)); [[ "$code" == 000 ]] && errors000=$((errors000+1))
  printf '%s,%s,%s,%s,%s,%s\n' "$(date -Is)" "$code" "$ms" "$replica" "$(is_ok "$code" && echo 1 || echo 0)" "$streak" >> "$out"; sleep "$interval"
done
echo "SONDEO_SUMMARY,${scenario},${path},${total},${ok},${errors5xx},${errors000},${first_failure_ms},${recovery_ms},${mttr_ms}"
echo "Solicitudes=$total ok=$ok errores=$errors http_5xx=$errors5xx http_000=$errors000 ruta=$path CSV=$out"
