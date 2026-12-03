# Diseño experimental reproducible

## Escalabilidad API

La campaña resumida en `results/summary.csv` contiene tres corridas de 30 s por tamaño, concurrencia 25 y endpoint `/api/status`. Se observaron cero errores y cero respuestas no 2xx. Promedios:

| Réplicas | RPS | Latencia media | p95 | p99 |
|---:|---:|---:|---:|---:|
| 1 | 717.3 | 40.9 ms | 139.4 ms | 184.2 ms |
| 2 | 1609.6 | 15.8 ms | 35.9 ms | 62.8 ms |
| 3 | 1617.6 | 15.5 ms | 29.8 ms | 43.0 ms |

El paso 2→3 agregó 0.5 % de RPS y redujo p99 en 31 %. El sistema comparte 3 CPU visibles entre balanceador, API, MySQL, Redis y generador. Esto hace plausible un techo de CPU compartido, aunque no demuestra causalidad aislada por sí solo; la captura `08b_iostat_campana_limpia.png` recoge `iostat` durante la campaña.

Para reproducir, ejecute `preflight.sh`, escale a N réplicas con `scale.sh N` y corra `bash scripts/load.sh N 3 30s 25` para N=1,2,3 sin carga concurrente ajena. Conserve las salidas por ejecución e informe versiones, duración, concurrencia y errores.

## Failover e integridad

Ejecute el sondeo y la inyección de falla según el procedimiento de `scripts/falla.sh`, guardando CSV y log. `estimated_mttr_ms` cubre acción de fallo, elección y restauración, no la indisponibilidad percibida por el usuario; esta se reporta con los errores y códigos HTTP del sondeo. Para MySQL el criterio de integridad es que todas las escrituras confirmadas estén persistidas (`confirmed_missing=0`), no la igualdad estricta de conteos, ya que una escritura cuyo cliente agotó el timeout puede haberse confirmado en el motor.

Los ensayos registraron API 3299 ms (16/16, cero errores), Redis 8858 ms (34/34, cero errores, valor preservado tras promoción) y dos failovers MySQL: 6320 ms (16/17 con un HTTP 000) y 5281 ms (25/25 sin errores). En ambas corridas de MySQL hubo cero escrituras confirmadas ausentes (`confirmed_missing=0`).

## Presión de memoria

Los modos `redis-high` y `redis-oom` operan en una instancia Redis descartable con volumen limpio, sin tocar el Redis persistente del stack. La prueba `redis-high` fijó `memory.high=96 MiB` y `memory.max=128 MiB`: bajo presión subieron PSI y `events_high`, mientras `events_max`, `oom` y `oom_kill` permanecieron en cero (p99 de 941.567 ms y 1 error en la repetición 2). La prueba `redis-oom` mantuvo `memory.high=max` y `memory.max=128 MiB`: `dmesg` registró procesos `redis-server` terminados por el OOM Killer y los contadores dejaron de estar disponibles después.

## Variables y límites

Registre versión de Docker/Compose, kernel, cgroup, CPU/RAM, imágenes, duración, concurrencia, réplicas, repeticiones, errores y métricas de CPU/PSI/E/S disponibles. En WSL2, `iostat`/`pidstat` reflejan el entorno del host/VM; sin instrumentación por contenedor no se debe atribuir actividad a un volumen específico.

## Referencia de pruebas adicionales con `wrk`

Como referencia reproducible si se instala `wrk` en el host Linux (`mkdir -p results/raw`), las pruebas sobre el balanceador siguen el formato:

```bash
bash scripts/scale.sh 3 && sleep 8
for rep in 1 2 3; do
  wrk -t2 -c25 -d30s --latency http://127.0.0.1:8082/api/status > "results/raw/wrk_n3_rep${rep}.txt"
done
```
