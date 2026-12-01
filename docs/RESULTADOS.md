# Resultados y estado de validación

Mediciones del laboratorio WSL2/Docker Desktop; son resultados del host compartido y no estimaciones de producción. La captura de entorno registra Docker Engine 29.10.1, Compose 5.8.1, cgroups v2/cgroupfs, 3 CPU y 5.8 GiB. Los artefactos de las corridas están en `results/`.

## Validación

| Elemento | Estado | Resultado |
|---|---|---|
| Stack y aplicación | Validado | 12 servicios healthy; API, assets, MySQL online=3, quórum Redis y operación write/read-back validados. |
| cgroups v2 | Validado | Límites por servicio observados en la captura 05. |
| Memoria Redis / memory.high | Validado en contenedor descartable | high=100663296 (96 MiB), max=134217728 (128 MiB); PSI y eventos high subieron bajo presión; events_max=0, oom=0 y oom_kill=0. p99 alcanzó 941.567 ms y la repetición 2 registró un error. |
| Memoria Redis / OOM | Validado en contenedor descartable | high=max, max=128 MiB; dmesg mostró dos procesos redis-server terminados. Tras la muerte, los contadores no estuvieron disponibles; se registró un error. |
| Integridad MySQL | Validado en dos corridas | En ambas, confirmadas ⊆ persistidas (confirmed_missing=0); ver tabla de failover. |
| E/S | Validado con límite | iostat de campaña limpia está capturado; métricas del host WSL no atribuyen inequívocamente I/O por volumen. Captura por contenedor bajo escrituras: pendiente. |
| Capturas | Parcial | 13 PNG existentes. Capturas 07, 08 y 14 pendientes; 14 es opcional. |

Las dos pruebas de presión de memoria usaron Redis descartable con volumen limpio (0 claves, used_memory_human=1.01M), no el Redis persistente del stack. La evicción interna Redis y el OOM de cgroup son mecanismos distintos.

## Escalabilidad

`results/summary.csv` resume tres ejecuciones de 30 s por nivel, concurrencia 25, endpoint `/api/status`, sin errores ni respuestas no 2xx.

| Réplicas API | RPS promedio | Latencia media | p95 | p99 |
|---:|---:|---:|---:|---:|
| 1 | 717.3 | 40.9 ms | 139.4 ms | 184.2 ms |
| 2 | 1609.6 | 15.8 ms | 35.9 ms | 62.8 ms |
| 3 | 1617.6 | 15.5 ms | 29.8 ms | 43.0 ms |

De una a dos réplicas el rendimiento creció; de dos a tres, RPS quedó casi plano (+0.5 %) mientras p99 mejoró. Las 3 CPU de la VM se comparten entre balanceador, MySQL, Redis, API y generador de carga, por lo que el techo de CPU es una explicación compatible con los datos, no una causa aislada demostrada. La captura 08 (análisis de cuello) y la medición de E/S por contenedor son **pendientes**. La captura 08b muestra iostat de la campaña limpia; véase [EVIDENCIAS.md](../EVIDENCIAS.md).

## Failover medido

| Escenario | MTTR estimado | Sondeos | Integridad / observación |
|---|---:|---:|---|
| API, caída de réplica | 3299 ms | 16/16; 0 errores | La API continuó atendiendo durante la prueba. |
| Redis, pausa del primario | 8858 ms | 34/34; 0 errores | Sentinel promovió .4→.6; valor de caché preservado. |
| MySQL corrida 1: mysql1 cae, mysql3 asume | 6320 ms | 16/17; 1 HTTP 000 por timeout aprox. 4 s | 16 confirmadas, 18 persistidas; confirmed_missing=0. |
| MySQL corrida 2: mysql3 cae, mysql1 asume | 5281 ms | 25/25; 0 errores | 25 confirmadas, 26 persistidas; confirmed_missing=0. |

El MTTR reportado es el ciclo del ensayo (acción de fallo, elección y restauración), no el intervalo de indisponibilidad cliente. Este último se observa con errores de sondeo. Los conteos SQL no deben ser iguales: una escritura con timeout pudo persistir sin confirmación al cliente. El criterio de integridad es que cada escritura confirmada se encuentre en el conjunto persistido.

## Alcance y pendientes

La E/S observada en WSL puede incluir VHDX y montajes del host. No se atribuye a un volumen concreto sin medición específica. Captura 07 (E/S por contenedor), captura 08 (análisis de escalabilidad) y captura 14 (failover conjunto opcional) quedan **pendientes de medir**. No se completan cifras de otras campañas por inferencia.
