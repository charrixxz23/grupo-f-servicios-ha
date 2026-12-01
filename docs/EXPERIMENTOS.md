# Diseño experimental reproducible

## Escalabilidad API

La campaña limpia resumida en `results/summary.csv` contiene tres corridas de 30 s por tamaño, concurrencia 25 y endpoint `/api/status`. Se observaron cero errores y cero respuestas no 2xx. Promedios:

| Réplicas | RPS | Latencia media | p95 | p99 |
|---:|---:|---:|---:|---:|
| 1 | 717.3 | 40.9 ms | 139.4 ms | 184.2 ms |
| 2 | 1609.6 | 15.8 ms | 35.9 ms | 62.8 ms |
| 3 | 1617.6 | 15.5 ms | 29.8 ms | 43.0 ms |

El paso 2→3 agregó 0.5 % de RPS y redujo p99. El sistema comparte 3 CPU visibles entre balanceador, API, MySQL, Redis y generador. Esto hace plausible un techo de CPU compartido, pero no demuestra causalidad por sí solo; la captura 08 de análisis completo está pendiente y 08b contiene iostat de la campaña limpia.

Para reproducir, ejecute preflight, escale a N réplicas y use `bash scripts/load.sh N 3 30s 25` para N=1,2,3 sin carga concurrente ajena. Conserve las salidas por ejecución y no mezcle campañas con deriva del host. Informe versiones, calentamiento, duración, concurrencia y errores. Los valores de una campaña distinta o antes/después que no estén en `results/` quedan **pendientes de medir**.

## Failover e integridad

Ejecute el sondeo y la inyección de falla en terminales separadas según el procedimiento de `scripts/falla.sh`. Guarde CSV y log. `estimated_mttr_ms` cubre acción de fallo, elección y restauración, no la indisponibilidad del usuario; reporte por separado errores/códigos del sondeo. Para MySQL el criterio de integridad es confirmadas ⊆ persistidas (`confirmed_missing=0`), no igualdad de los conteos. Una escritura con timeout al cliente puede haberse persistido.

La ronda 3 registró API 3299 ms (16/16, cero errores), Redis 8858 ms (34/34, cero errores, valor preservado tras promoción) y dos failovers MySQL: 6320 ms, 16/17 con un HTTP 000, y 5281 ms, 25/25 sin errores. Las dos corridas MySQL tuvieron cero confirmadas ausentes. La captura opcional de failover conjunto 14 está pendiente.

## Presión de memoria

Los modos de memoria operan en una instancia Redis descartable con volumen limpio, no sobre Redis persistente del stack. La prueba `redis-high` fijó memory.high=96 MiB y memory.max=128 MiB. Bajo presión subieron PSI y eventos high; events_max/oom/oom_kill permanecieron en cero. p99 llegó a 941.567 ms y la repetición 2 tuvo un error. La prueba `redis-oom` mantuvo memory.high=max y memory.max=128 MiB; dmesg registró procesos redis-server terminados por OOM, y los contadores no se pudieron leer después. No intercambiar estos resultados: memory.high produce presión/reclaim sin OOM en la corrida observada; memory.max permitió la terminación.

## Variables y límites

Registre versión Docker/Compose, kernel, cgroup, CPU/RAM, imágenes, carga/duración, réplicas, calentamiento, repeticiones, errores y métricas de CPU/PSI/E/S disponibles. En WSL, iostat/pidstat son observaciones del host/VM; sin captura por contenedor no atribuya actividad a un volumen específico.

## Campaña wrk E1–E9

Los ensayos de esta tabla describen procedimientos históricos/reproducibles, no resultados de la campaña limpia anterior. Ejecute `mkdir -p results/raw`; sustituya `URL` según corresponda. Mantenga la condición documentada, escale con `bash scripts/scale.sh N` y espere 8 s. El anexo no conserva las órdenes originales que aplicaron cuotas CPU: no se inventa aquí una orden. E3 tiene RPS no registrado y E9 sigue pendiente.

| Ensayo | Preparación/condición anotada | Comando |
|---|---|---|
| E1, tres repeticiones | API 3; LB 0.5 CPU; /api/status | `for rep in 1 2 3; do wrk -t2 -c25 -d30s --latency http://127.0.0.1:8082/api/status > "results/raw/wrk_E1_rep${rep}.txt"; done` |
| E2, tres repeticiones | API 3; LB 0.5 CPU; /health | `for rep in 1 2 3; do wrk -t2 -c25 -d30s --latency http://127.0.0.1:8082/health > "results/raw/wrk_E2_rep${rep}.txt"; done` |
| E3, tres repeticiones | API 3; LB 1.5 CPU; /health | `for rep in 1 2 3; do wrk -t2 -c25 -d30s --latency http://127.0.0.1:8082/health > "results/raw/wrk_E3_rep${rep}.txt"; done` |
| E4, n=1/2/3 | LB 1.5 CPU; repetir por escala | `for rep in 1 2 3; do wrk -t2 -c25 -d30s --latency http://127.0.0.1:8082/api/status > "results/raw/wrk_E4_n${N}_rep${rep}.txt"; done` |
| E5a | Redis 0.5 CPU; vecinos detenidos | `wrk -t2 -c25 -d30s --latency http://127.0.0.1:8082/api/status > results/raw/wrk_E5a.txt` |
| E5b, tres repeticiones | Redis 1.5 CPU | `for rep in 1 2 3; do wrk -t2 -c25 -d30s --latency http://127.0.0.1:8082/api/status > "results/raw/wrk_E5b_rep${rep}.txt"; done` |
| E6a | Concurrencia 25 | `wrk -t2 -c25 -d30s --latency http://127.0.0.1:8082/api/status > results/raw/wrk_E6a.txt` |
| E6b, c=50/100 | Guardar ambas concurrencias | `wrk -t2 -c50 -d30s --latency http://127.0.0.1:8082/api/status > results/raw/wrk_E6b_c50.txt`; repetir con `-c100` |
| E7 | Referencia y escalas 1/2/3 | Guardar tres repeticiones por n en archivos separados `wrk_E7_nN_rep1.txt` a `rep3.txt`. |
| E8a/E8b | LB 0.5 CPU con vecinos activos / LB 1.5 CPU con vecinos detenidos | Ejecutar tres repeticiones de `wrk -t2 -c25 -d30s --latency` y distinguir E8a de E8b en los nombres. |
| E9 | Separación de rutas | **Pendiente de medir**; guardar las salidas antes de resumir. |

La presencia de un comando no implica que el ensayo se haya ejecutado. Las cifras de E1–E9 no adjuntas quedan pendientes de medir.
