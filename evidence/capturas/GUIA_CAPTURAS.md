# Guía secuencial de capturas de la ronda 3

En Ubuntu/WSL2, desde la raíz del repositorio, muestre el PS1 y la hora:

```bash
cd ~/grupo-f-servicios-ha
export PS1='\[\e[1;36m\][UTP-HA | WSL2 | \u | \D{%H:%M:%S}]\[\e[0m\]:\[\e[1;33m\]\w\[\e[0m\]\$ '
```

Conserve los nombres exactos de los PNG existentes. No genere capturas sustitutivas. Para pruebas con fallos, valide antes stack y procedimiento.

| N.º | Requisito | Archivo PNG | Estado y evidencia |
|---:|---|---|---|
| 01 | Entorno, Docker y cgroups v2 | `01_preflight_docker.png` | Capturada: Docker 29.10.1, cgroups v2/cgroupfs, Compose 5.8.1, 46 conexiones/60, 5.8 GiB y 3 CPU. |
| 02 | Arquitectura HA saludable | `02_stack_salud.png` | Capturada: 12 servicios healthy. |
| 03 | Validación funcional | `03_verify_ha.png` | Capturada: VALIDATED, API/assets, MySQL online=3, Redis quorum y write/read-back. |
| 04 | Procesos e hilos | `04_procesos_hilos.png` | Capturada: mysqld PID 1, 56 hilos, single-primary. |
| 05 | Presupuesto cgroups | `05_cgroups_servicios.png` | Capturada: mysql1 y redis-primary; valores en `EVIDENCIAS.md`. |
| 06 | Filesystem y page cache | `06_almacenamiento_cache.png` | Capturada: volúmenes nombrados, HTTP 200 y Cached sin cambio tras cinco lecturas. Métrica host WSL. |
| 07 | E/S por contenedor bajo escrituras | `07_io_por_contenedor.png` | **PENDIENTE**: no hay PNG; no atribuir E/S individual por contenedor. |
| 08 | Escalado y análisis | `08_escalado_analisis.png` | **PENDIENTE**: existe `results/summary.csv` e iostat 08b; falta captura de `analisis_cuello.py`. |
| 08b | iostat de campaña limpia | `08b_iostat_campana_limpia.png` | Capturada: await/%util en scale2/scale3; no atribuye por sí sola cuello de botella. |
| 09 | Redis bajo `memory.high` | `09_redis_memory_high.png` | Capturada: Redis descartable, high=96 MiB, max=128 MiB; p99 941.567 ms y un error en repetición 2; PSI/eventos aumentan, sin OOM. |
| 10 | OOM por `memory.max` | `10_redis_oom_dmesg.png` | Capturada: high=max, max=128 MiB; dmesg registra procesos redis-server terminados. Redis descartable. |
| 11 | Failover API | `11_failover_api.png` | Capturada: MTTR 3299 ms, 16 éxitos, 0 errores. |
| 12 | Failover Redis / Sentinel | `12_failover_redis.png` | Capturada: pausa, MTTR 8858 ms, 34 éxitos, 0 errores. |
| 12b | Log de promoción Sentinel | `12b_failover_redis_promocion_log.png` | Capturada: master .4→.6, nuevo master, valor preservado. |
| 13 | Failover MySQL | `13_failover_mysql.png` | Capturada: mysql3→mysql1, MTTR 5281 ms, 25 éxitos, confirmed_missing=0. Reportar también corrida 1 en `EVIDENCIAS.md`. |
| 14 | Failover conjunto (opcional) | `14_failover_todo.png` | **PENDIENTE**: no hay captura de la secuencia completa. |

## Reglas y límites

- `estimated_mttr_ms` mide el ciclo del ensayo, incluida acción, elección y restauración; la indisponibilidad observada por el cliente se expresa con errores de sondeo.
- Integridad MySQL: escrituras confirmadas deben ser subconjunto de persistidas (`confirmed_missing=0`). Filas extra pueden incluir escrituras cuyo cliente recibió timeout y no prueban pérdida.
- Capturas 09 y 10 son escenarios diferentes en Redis descartable con volumen limpio, no en Redis persistente del stack.
- Escalabilidad: use tres corridas por tamaño en `results/summary.csv`. De 2 a 3 réplicas el RPS queda casi plano (+0.5 %) y p99 mejora; CPU compartida es hipótesis explicativa, no causalidad aislada.
- Mediciones/capturas no disponibles en PNG o `results/`: **pendiente de medir**.
