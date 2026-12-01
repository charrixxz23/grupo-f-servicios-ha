#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
source "$ROOT/scripts/common.sh"
assert_eq() {
  local label="$1" expected="$2" actual="$3"
  [[ "$actual" == "$expected" ]] || { printf 'FAIL %s: esperado=%s obtenido=%s\n' "$label" "$expected" "${actual:-vacío}" >&2; exit 1; }
  printf 'PASS %s=%s\n' "$label" "$actual"
}
fixtures="$ROOT/tests/parsers"
assert_eq wrk_ms 74.47 "$(parse_p99_wrk "$fixtures/wrk_ms.txt")"
assert_eq wrk_s 1200 "$(parse_p99_wrk "$fixtures/wrk_s.txt")"
assert_eq wrk_us 0.85 "$(parse_p99_wrk "$fixtures/wrk_us.txt")"
assert_eq hey_seconds 45 "$(parse_p99_hey "$fixtures/hey.txt")"
assert_eq redis_csv 1.231 "$(parse_p99_redis_csv "$fixtures/redis.csv")"
