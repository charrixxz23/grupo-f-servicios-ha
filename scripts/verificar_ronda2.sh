#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname -- "$0")/.."

failures=0
pass() { printf 'PASS | %s\n' "$1"; }
fail() { printf 'FAIL | %s\n' "$1"; failures=$((failures+1)); }
check() {
  local label="$1"; shift
  if "$@"; then pass "$label"; else fail "$label"; fi
}

mapfile -d '' -t shell_files < <(find . -type f -name '*.sh' -not -path './.git/*' -print0)
if ((${#shell_files[@]})) && bash -n "${shell_files[@]}"; then
  pass "bash -n: ${#shell_files[@]} scripts .sh"
else
  fail 'bash -n de todos los scripts .sh'
fi

mapfile -d '' -t python_files < <(find . -type f -name '*.py' -not -path './.git/*' -print0)
if ((${#python_files[@]})) && PYTHONPYCACHEPREFIX="${TMPDIR:-/tmp}/ronda2-pycache" python3 -m py_compile "${python_files[@]}"; then
  pass "py_compile: ${#python_files[@]} scripts .py"
else
  fail 'py_compile de todos los scripts .py'
fi

node_check() {
  if command -v node >/dev/null 2>&1; then
    node --check api/server.mjs
  elif command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    docker run --rm -v "$PWD/api:/app:ro" -w /app node:22-alpine node --check server.mjs
  else
    echo 'ERROR: node no está instalado y Docker no permite usar node:22-alpine.' >&2
    return 2
  fi
}
check 'node --check api/server.mjs (Node local o Node 22 en contenedor)' node_check
check 'fixtures de parser p99' bash scripts/test_parsers.sh
if command -v shellcheck >/dev/null 2>&1; then
  mapfile -d '' -t shell_files_for_lint < <(find . -type f -name '*.sh' -not -path './.git/*' -print0)
  check 'shellcheck de todos los scripts .sh' shellcheck "${shell_files_for_lint[@]}"
else
  printf 'INFO | shellcheck no está instalado; bash -n cubre sintaxis, no análisis estático adicional.\n'
fi

docker_ready=0
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  docker_ready=1
  pass 'Docker Engine accesible'
else
  fail 'Docker Engine accesible (requerido para Compose y memory_pressure --check)'
fi

compose_base() { docker compose --env-file .env.example -f docker-compose.yml config -q; }
compose_override() { docker compose --env-file .env.example -f docker-compose.yml -f docker-compose.nolimits.yml config -q; }
compose_nolimits_json() {
  docker compose --env-file .env.example -f docker-compose.yml -f docker-compose.nolimits.yml config --format json |
    python3 -c 'import json,sys; d=json.load(sys.stdin); empty=(None,"",{},[]); active=lambda v: any(active(x) for x in v.values()) if isinstance(v,dict) else any(active(x) for x in v) if isinstance(v,list) else v not in empty; keys=("cpus","mem_limit","mem_reservation","pids_limit","memswap_limit","cpu_shares"); bad=[f"{s}.{k}" for s,c in d.get("services",{}).items() for k in keys if active(c.get(k))]; bad += [f"{s}.deploy.resources" for s,c in d.get("services",{}).items() if active(c.get("deploy",{}).get("resources",{}))]; print("límites activos:", ", ".join(bad) if bad else "ninguno"); sys.exit(bool(bad))'
}
compose_mysql_tcp() {
  docker compose --env-file .env.example -f docker-compose.yml config --format json |
    python3 -c 'import json,sys; d=json.load(sys.stdin); names=("mysql1","mysql2","mysql3"); bad=[n for n in names if "-h127.0.0.1" not in str(d.get("services",{}).get(n,{}).get("healthcheck",{}).get("test",[]))]; print("healthcheck TCP:", ", ".join(n for n in names if n not in bad) if not bad else "faltan en "+", ".join(bad)); sys.exit(bool(bad))'
}
if (( docker_ready )); then
  check 'docker compose config -q (base)' compose_base
  check 'docker compose config -q (base + nolimits)' compose_override
  check 'Compose nolimits no conserva límites efectivos' compose_nolimits_json
  check 'healthcheck MySQL usa TCP en mysql1, mysql2, mysql3' compose_mysql_tcp
else
  fail 'docker compose config -q (base), omitido: Docker no disponible'
  fail 'docker compose config -q (base + nolimits), omitido: Docker no disponible'
  fail 'Compose nolimits sin límites, omitido: Docker no disponible'
  fail 'healthcheck MySQL TCP, omitido: Docker no disponible'
fi

prepare_env() {
  [[ -f .env ]] && return 0
  if ! command -v openssl >/dev/null 2>&1; then
    echo 'ERROR: no existe .env y falta openssl para generarlo sin iniciar el stack.' >&2
    return 1
  fi
  umask 077
  cp .env.example .env || return 1
  for key in MYSQL_ROOT_PASSWORD MYSQL_APP_PASSWORD REDIS_PASSWORD; do
    value="$(openssl rand -hex 24)" || return 1
    sed -i "s/^${key}=.*/${key}=${value}/" .env || return 1
  done
  chmod 600 .env
  return 0
}

if (( docker_ready )) && prepare_env; then
  check 'memory_pressure.sh --check (sin carga; Redis descartable temporal)' bash scripts/memory_pressure.sh --check
elif (( docker_ready )); then
  fail 'memory_pressure.sh --check; no se pudo preparar .env con secretos locales'
else
  fail 'memory_pressure.sh --check, omitido: Docker no disponible'
fi

check 'verificación de coherencia de cifras disponibles' bash scripts/verificar_cifras.sh

if (( failures )); then
  printf 'RESULTADO: FAIL (%d comprobaciones fallidas). No ejecute pruebas de carga/limpieza hasta corregirlas.\n' "$failures"
  exit 1
fi
printf 'RESULTADO: PASS (todas las comprobaciones de esta ronda terminaron correctamente).\n'
