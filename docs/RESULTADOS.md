# Resultados y estado de validación

Mediciones del laboratorio WSL2/Docker Desktop; corresponden al host compartido y no equivalen a un entorno productivo distribuido. El entorno de pruebas registra Docker Engine 29.10.1, Compose 5.8.1, cgroups v2/cgroupfs, 3 CPU y 5.8 GiB de RAM. Los artefactos de las corridas están en `results/`.

## Validación

| Elemento | Estado | Resultado |
|---|---|---|
| Stack y aplicación | Validado | Servicios `healthy`; API, assets, MySQL `online=3`, quórum Redis y operación write/read-back validados. |
| cgroups v2 | Validado | Límites efectivos (`cpu.max`, `memory.max`, `pids.max`, `oom_score_adj`) verificados en `05_cgroups_servicios.png`. |
| Memoria Redis / `memory.high` | Validado (aislado) | `high=100663296` (96 MiB), `max=134217728` (128 MiB); PSI y `events_high` subieron bajo presión con `oom_kill=0`; p99 alcanzó 941.567 ms (1 error en rep. 2). |
| Memoria Redis / OOM | Validado (aislado) | `high=max`, `max=128 MiB`; `dmesg` registró dos procesos `redis-server` terminados por OOM Killer. |
| Integridad MySQL | Validado en dos corridas | En ambas corridas, todas las escrituras confirmadas persistieron (`confirmed_missing=0`). |
| E/S y almacenamiento | Validado con límite de entorno | Volúmenes persistentes e `iostat` de la campaña capturados (`06_almacenamiento_cache.png`, `08b_iostat_campana_limpia.png`); en WSL2 las métricas del host no aíslan E/S por volumen individual. |

Ambas pruebas de presión de memoria usaron Redis descartable con volumen limpio (0 claves, `used_memory_human=1.01M`), sin afectar al servicio Redis persistente del stack. La evicción interna de Redis y el OOM de cgroup v2 son mecanismos independientes.

## Escalabilidad

`results/summary.csv` resume tres ejecuciones de 30 s por nivel, concurrencia 25, endpoint `/api/status`, sin errores ni respuestas no 2xx.

| Réplicas API | RPS promedio | Latencia media | p95 | p99 |
|---:|---:|---:|---:|---:|
| 1 | 717.3 | 40.9 ms | 139.4 ms | 184.2 ms |
| 2 | 1609.6 | 15.8 ms | 35.9 ms | 62.8 ms |
| 3 | 1617.6 | 15.5 ms | 29.8 ms | 43.0 ms |

De una a dos réplicas el rendimiento creció ×2.24; de dos a tres, el RPS quedó casi plano (+0.5 %) mientras la latencia p99 bajó 31 %. Como las 3 CPU de la VM se comparten entre balanceador, MySQL, Redis, API y generador de carga, un techo de CPU compartido es una explicación compatible con los datos, no una causa aislada demostrada. Véase [EVIDENCIAS.md](../EVIDENCIAS.md).

## Failover medido

| Escenario | MTTR estimado | Sondeos | Integridad / observación |
|---|---:|---:|---|
| API, caída de réplica | 3299 ms | 16/16; 0 errores | La API continuó atendiendo durante la prueba. |
| Redis, pausa del primario | 8858 ms | 34/34; 0 errores | Sentinel promovió `.4`→`.6`; valor de caché preservado. |
| MySQL corrida 1: `mysql1` cae, `mysql3` asume | 6320 ms | 16/17; 1 HTTP 000 por timeout aprox. 4 s | 16 confirmadas, 18 persistidas; `confirmed_missing=0`. |
| MySQL corrida 2: `mysql3` cae, `mysql1` asume | 5281 ms | 25/25; 0 errores | 25 confirmadas, 26 persistidas; `confirmed_missing=0`. |

El MTTR reportado mide el ciclo completo del ensayo (acción de fallo, elección y restauración), no el intervalo de indisponibilidad cliente, que se evalúa mediante los errores del sondeo. Los conteos SQL no requieren igualdad exacta: una escritura con timeout puede persistir sin confirmación al cliente. El criterio de integridad es que toda escritura confirmada esté persistida (`confirmed_missing=0`).

## Alcance del entorno

La E/S observada desde WSL2 puede incluir actividad del disco virtual (VHDX) y montajes del host, por lo que no se atribuye a un volumen concreto sin instrumentación específica por contenedor.
