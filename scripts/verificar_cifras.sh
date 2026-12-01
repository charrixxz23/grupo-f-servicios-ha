#!/usr/bin/env bash
set -euo pipefail
source "$(dirname -- "$0")/common.sh"
shopt -s nullglob
files=(results/raw/pressure_high_*.json)
if ((${#files[@]} == 0)); then
  echo 'PENDIENTE: no hay results/raw/pressure_high_*.json para reconciliar.'
  exit 0
fi
python3 - "${files[@]}" <<'PY'
import json, sys
print('archivo,requests,rps,p99_ms')
for path in sys.argv[1:]:
    try:
        with open(path, encoding='utf-8') as source:
            row = json.load(source)
        print(f"{path},{row.get('requests','NA')},{row.get('rps','NA')},{row.get('p99_ms','NA')}")
    except (OSError, ValueError) as error:
        print(f'{path},ERROR,{type(error).__name__},ERROR')
PY
