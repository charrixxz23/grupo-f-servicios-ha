# Evidencias del laboratorio

Todas las cifras corresponden a las capturas en `evidence/capturas/` y a los archivos CSV/logs guardados en `results/`. En la terminal Linux (WSL2 o VM), se utiliza un prompt `PS1` personalizado con hora visible:

```bash
export PS1='\[\e[1;36m\][UTP-HA | WSL2 | \u | \D{%H:%M:%S}]\[\e[0m\]:\[\e[1;33m\]\w\[\e[0m\]\$ '
```

| N.º | Archivo | Evidencia |
|---:|---|---|
| 01 | `01_preflight_docker.png` | Docker Engine 29.10.1, cgroups v2/cgroupfs, Compose 5.8.1, 46 conexiones presupuestadas/60, 5.8 GiB y 3 CPU. |
| 02 | `02_stack_salud.png` | Servicios del stack en estado `healthy`. |
| 03 | `03_verify_ha.png` | API, assets, MySQL `online=3`, quórum Redis y lectura/escritura validados. |
| 04 | `04_procesos_hilos.png` | MySQL PID 1 `mysqld`, 56 hilos y Group Replication single-primary. |
| 05 | `05_cgroups_servicios.png` | Límites cgroups v2 de `mysql1` y `redis-primary`. |
| 06 | `06_almacenamiento_cache.png` | Volúmenes Docker y assets HTTP 200; `Cached` sin variación tras cinco lecturas (métrica del host WSL). |
| 08b | `08b_iostat_campana_limpia.png` | `await` y `%util` durante la campaña de escalabilidad. |
| 09 | `09_redis_memory_high.png` | Redis descartable: `memory.high=96 MiB` y `memory.max=128 MiB`; presión, PSI, eventos `high` y p99. |
| 10 | `10_redis_oom_dmesg.png` | Redis descartable: `memory.high=max`, `memory.max=128 MiB`; `dmesg` registra OOM sobre `redis-server`. |
| 11 | `11_failover_api.png` | API: MTTR 3299 ms; 16/16 sondeos exitosos, cero errores. |
| 12 | `12_failover_redis.png` | Redis pause: MTTR 8858 ms; 34/34 sondeos exitosos. |
| 12b | `12b_failover_redis_promocion_log.png` | Sentinel promovió `.4` a `.6`; rol `master` y valor de caché preservado. |
| 13 | `13_failover_mysql.png` | `mysql3` detenido, `mysql1` asume; MTTR 5281 ms; 25/25 sondeos; `confirmed_missing=0`. |
| 13b | `13b_failover_mysql_ids_corrida1.png` | Reconciliación por IDs de la corrida 1 de MySQL: todas las escrituras confirmadas persistieron (`confirmed_missing=0`). |

## Interpretación de las mediciones

- `estimated_mttr_ms` mide el ciclo completo del ensayo (inyección de fallo, elección y restauración); la indisponibilidad percibida por el cliente se reporta mediante los errores del sondeo.
- **MySQL (dos corridas):**
  - Corrida 1: `mysql1` detenido, `mysql3` asume; MTTR 6320 ms, 1 error/17 sondeos (timeout aprox. 4 s, HTTP 000), 16 escrituras confirmadas y 18 filas persistidas.
  - Corrida 2: `mysql3` detenido, `mysql1` asume; MTTR 5281 ms, 25/25 éxitos, 25 confirmadas y 26 persistidas.
  - En ambas corridas todas las escrituras confirmadas están persistidas (`confirmed_missing=0`). Las filas adicionales corresponden a escrituras en vuelo cuyo cliente agotó el tiempo de espera.
- **Presión de memoria (capturas 09 y 10):** ejecutadas en un contenedor Redis descartable con volumen limpio (0 claves, `used_memory_human=1.01M`), sin afectar al Redis persistente del stack. Con `memory.high=96 MiB` y `memory.max=128 MiB` crecieron los eventos `high` y el PSI con `oom_kill=0` (p99 de 941.567 ms y 1 error en la repetición 2). Con `memory.high=max` y `memory.max=128 MiB`, `dmesg` registró la terminación de `redis-server` por OOM Killer.
- **Escalabilidad (`results/summary.csv`):** tres corridas de 30 s por configuración, concurrencia 25, cero errores. 1 réplica: 717.3 RPS (media 40.9 ms, p95 139.4 ms, p99 184.2 ms); 2 réplicas: 1609.6 RPS (15.8 ms, 35.9 ms, 62.8 ms); 3 réplicas: 1617.6 RPS (15.5 ms, 29.8 ms, 43.0 ms). De 2 a 3 réplicas el RPS subió 0.5 % mientras la latencia p99 bajó 31 %. El límite de 3 CPU compartidas es una explicación compatible, no una causalidad aislada demostrada.
