#!/bin/sh
set -eu

hosts="mysql1 mysql2 mysql3"
deadline=$(( $(date +%s) + 120 ))
for host in $hosts; do
  ready=0
  printf 'Esperando conexión TCP a %s:3306 (límite global de 120 s)...\n' "$host"
  while [ "$(date +%s)" -lt "$deadline" ]; do
    if command -v mysqladmin >/dev/null 2>&1; then
      if MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysqladmin ping -h"$host" -P3306 -uroot --silent >/dev/null 2>&1; then ready=1; break; fi
    elif command -v mysqlsh >/dev/null 2>&1; then
      if printf '%s\n' "$MYSQL_ROOT_PASSWORD" | mysqlsh --sql --uri="root@$host:3306" --passwords-from-stdin -e 'SELECT 1' >/dev/null 2>&1; then ready=1; break; fi
    else
      echo 'ERROR: db-setup no contiene mysqladmin ni mysqlsh para verificar TCP.' >&2
      exit 2
    fi
    sleep 2
  done
  if [ "$ready" -ne 1 ]; then
    echo "ERROR: $host:3306 no aceptó conexiones TCP antes del límite de 120 s." >&2
    exit 2
  fi
done

printf '%s\n' "$MYSQL_ROOT_PASSWORD" | mysqlsh --uri=root@mysql1:3306 --passwords-from-stdin --js -f /scripts/cluster.js
