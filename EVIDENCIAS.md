# Evidencias de la ronda 3

Todas las cifras corresponden a los PNG y a CSV/logs de `results/`. En Ubuntu/WSL2, mantenga visible el PS1 y la hora:

```bash
cd ~/grupo-f-servicios-ha
export PS1='\[\e[1;36m\][UTP-HA | WSL2 | \u | \D{%H:%M:%S}]\[\e[0m\]:\[\e[1;33m\]\w\[\e[0m\]\$ '
```

La guía secuencial está en [GUIA_CAPTURAS.md](evidence/capturas/GUIA_CAPTURAS.md). Los PNG existentes son evidencia real; lo ausente queda pendiente.

| N.º | Archivo | Evidencia |
|---:|---|---|
| 01 | `01_preflight_docker.png` | Docker Engine 29.10.1, cgroups v2/cgroupfs, Compose 5.8.1, 46 conexiones presupuestadas/60, 5.8 GiB y 3 CPU. |
| 02 | `02_stack_salud.png` | 12 servicios healthy. |
| 03 | `03_verify_ha.png` | API, assets, MySQL online=3, quórum Redis y lectura/escritura validados. |
| 04 | `04_procesos_hilos.png` | MySQL PID 1 mysqld, 56 hilos y Group Replication single-primary. |
| 05 | `05_cgroups_servicios.png` | Límites cgroups de mysql1 y redis-primary. |
| 06 | `06_almacenamiento_cache.png` | Volúmenes Docker y HTTP 200; Cached no cambió tras cinco lecturas. Métrica host WSL, no atribuible al volumen. |
| 07 | **PENDIENTE** — `07_io_por_contenedor.png` | No se capturó auditoría de E/S por contenedor bajo escrituras. |
| 08 | **PENDIENTE** — `08_escalado_analisis.png` | Hay summary.csv e iostat limpio; falta captura de `analisis_cuello.py`. |
| 08b | `08b_iostat_campana_limpia.png` | await y %util durante la campaña limpia de escalabilidad. |
| 09 | `09_redis_memory_high.png` | Redis descartable: memory.high=96 MiB y memory.max=128 MiB; presión, PSI, eventos y p99. |
| 10 | `10_redis_oom_dmesg.png` | Redis descartable: memory.high=max, memory.max=128 MiB; dmesg registra OOM sobre redis-server. |
| 11 | `11_failover_api.png` | API: MTTR 3299 ms; 16/16 sondeos exitosos, cero errores. |
| 12 | `12_failover_redis.png` | Redis pause: MTTR 8858 ms; 34/34 sondeos exitosos. |
| 12b | `12b_failover_redis_promocion_log.png` | Sentinel promovió .4 a .6; rol master y valor de caché preservado. |
| 13 | `13_failover_mysql.png` | mysql3 detenido, mysql1 asume; MTTR 5281 ms; 25/25 sondeos; confirmed_missing=0. |
| 14 | **PENDIENTE** — `14_failover_todo.png` (opcional) | No se capturó secuencia conjunta app→Redis→MySQL. |

## Interpretación de las mediciones

- `estimated_mttr_ms` es el ciclo del ensayo (acción de fallo, elección y restauración); no es la indisponibilidad observada por el cliente. Esta se reporta con errores del sondeo.
- MySQL tiene dos corridas. Corrida 1: mysql1 detenido, mysql3 asume; MTTR 6320 ms, 1 error/17 sondeos (timeout aprox. 4 s, HTTP 000), 16 escrituras confirmadas y 18 filas persistidas. Corrida 2: mysql3 detenido, mysql1 asume; MTTR 5281 ms, 25/25 éxitos, 25 confirmadas y 26 persistidas. En ambas, todas las confirmadas están persistidas (`confirmed_missing=0`). Filas extra son escrituras no confirmadas al cliente; no son evidencia de pérdida ni se exige igualdad de conteos.
- Captura 09: `memory.high=96 MiB`, `memory.max=128 MiB`. Eventos high y PSI aumentaron; events_max, oom y oom_kill quedaron en cero. p99 llegó a 941.567 ms y hubo un error en repetición 2.
- Captura 10: `memory.high=max`, `memory.max=128 MiB`; dmesg registró al OOM Killer terminando redis-server. Luego los contadores no estuvieron disponibles y hubo un error.
- Ambas pruebas de memoria fueron en Redis descartable y volumen limpio (inicio: 0 claves, used_memory_human=1.01M), no en Redis del stack.
- `results/summary.csv`: tres corridas de 30 s por fila, concurrencia 25, cero errores. 1 réplica: 717.3 RPS, media 40.9 ms, p95 139.4 ms, p99 184.2 ms. 2: 1609.6 RPS, 15.8 ms, 35.9 ms, 62.8 ms. 3: 1617.6 RPS, 15.5 ms, 29.8 ms, 43.0 ms. De 2 a 3 réplicas RPS aumentó 0.5 % y p99 mejoró. El límite de 3 CPU compartidas es explicación compatible, no causalidad demostrada.

Datos no disponibles en estas instrucciones ni en `results/`: **pendiente de medir**. No edite PDF, DOCX ni PPTX.
