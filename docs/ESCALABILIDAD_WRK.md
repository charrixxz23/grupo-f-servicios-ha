# Escalabilidad medida con wrk

## Método

La fuente de las cifras de este documento es únicamente el anexo de mediciones entregado por el grupo. El entorno fue WSL2 con 3 vCPU. La ruta de aplicación fue `GET /api/status` (una consulta MySQL y una llamada `INFO` a Redis, secuenciales). Cada medición wrk se planteó como `wrk -t2 -c25 -d30s --latency URL`, salvo las pruebas E6b que variaron la concurrencia. Se hicieron tres repeticiones cuando el anexo contiene tres valores. Tras escalar se dejó un calentamiento de 8 s; a mitad de carga se tomaron muestras de `mpstat` y `docker stats`. Las cifras ausentes se dejan como `N/D`.

Las tablas mantienen separadas las tres campañas porque el host cambió de régimen. `n` es el número de réplicas API. Las latencias p99 están en milisegundos.

## Campaña 1 — 14:20–14:36, régimen lento

| Experimento | Ruta / condición registrada | n | RPS por repetición | p99 por repetición (ms) | Nota |
|---|---|---:|---|---|---|
| Loadgen de referencia | `/api/status`, c=25, 30 s | 1 | 666 / 352 / 657 | N/D | Mediana 657; 352 es atípica (>30% de la mediana). |
| Loadgen de referencia | `/api/status`, c=25, 30 s | 2 | 576 / 614 / 637 | N/D | Mediana 614. |
| Loadgen de referencia | `/api/status`, c=25, 30 s | 3 | 572 / 603 / 593 | N/D | Mediana 593. |
| E1 | `/api/status`, LB 0.5 CPU | 3 | 983 / 992 / 997 | 102.8 / 84.2 / 85.4 | Tres repeticiones. |
| E2 | `/health`, LB 0.5 CPU | 3 | 1365 / 1338 / 1353 | 59.95 / 58.28 / 60.38 | Tres repeticiones. |
| E3 | `/health`, LB 1.5 CPU | 3 | 1643 / 1696 / N/D | 36.94 / 33.51 / 41.79 | Tercer RPS no quedó registrado. |
| E4 | `/api/status`, LB 1.5 CPU | 1 | 892 / 523 / 674 | 76.5 / 149.5 / 118.6 | Tres repeticiones. |
| E4 | `/api/status`, LB 1.5 CPU | 2 | 1024 / 1060 / 1058 | 107.1 / 75.5 / 65.3 | Tres repeticiones. |
| E4 | `/api/status`, LB 1.5 CPU | 3 | 985 / 1012 / 976 | 112.8 / 78.4 / 77.2 | Tres repeticiones. |
| E5a | Redis 0.5 CPU, LB 1.5 CPU, vecinos detenidos | 3 | 1170 | 60.58 | Un valor; no se infieren repeticiones. |
| E5b | Redis 1.5 CPU | 3 | 1188 / 1175 / 1171 | 56.0 / 52.1 / 56.5 | Tres repeticiones. |

Instantánea de E5a: CPU de API 31.9%, 42.1%, 31.2%; LB 39.7%; mysql1 25.2%; redis-primary 10.6%; Sentinels 1%, 7.4%, 0.9%; stack aproximadamente 2.15 CPU. El máximo de `%util` fue 17.6 en `sdg`, 4.4 en `sdc` y 1.6 en `sdf`. Una muestra de 200 peticiones se distribuyó 70/59/71 entre las tres API.

## Campaña 2 — 14:38–14:53, régimen rápido

| Experimento | Ruta / condición registrada | n | RPS por repetición | p99 por repetición (ms) | Otros datos registrados |
|---|---|---:|---|---|---|
| E6a | `/api/status`, LB 1.5 CPU, c=25 | 3 | 2553 | 26.65 | Una medición anotada. `mpstat`: usr 37.42%, sys 28.69%, soft 17.35%, idle 16.42%. |
| E6b | `/api/status`, c=50 | 3 | 2587 / 2689 / 2652 | 51.8 / 43.9 / 46.4 | Latencia media 19.7 / 18.8 / 19.1 ms. |
| E6b | `/api/status`, c=100 | 3 | 2868 / 2607 / 2653 | 76.0 / 81.4 / 78.4 | Latencia media 35.1 / 38.6 / 37.8 ms. |
| E8a | LB 0.5 CPU, vecinos activos | 3 | 2485 / 2451 / 2535 | 24.8 / 24.3 / 24.6 | Tres repeticiones. |
| E8b | LB 1.5 CPU, vecinos detenidos | 3 | 2587 / 2531 / 2564 | 22.8 / 21.9 / 22.0 | Tres repeticiones. |

En E8b, `mpstat` por CPU indicó idle 7.85%, 28.57% y 5.65% (promedio 13.82%); usr 38.87%, sys 30.70% y soft 16.61%. `docker stats`: API 43.1%, 35.8%, 38.2%; LB 46.9%; mysql1 19.1%; Redis 12.1%; stack aproximadamente 2.04 CPU.

## Campaña 3 — E7, 14:52–15:00, régimen lento durante la medición

| Experimento | n | RPS por repetición | p99 por repetición (ms) | Idle VM | CPU API |
|---|---:|---|---|---:|---:|
| E7 referencia inicial | 3 | 2648 | 23.15 | N/D | N/D |
| E7 | 1 | 564 / 1001 / 881 | 120.1 / 105.0 / 111.3 | 65.08% | 17.08% |
| E7 | 2 | 1218 / 1252 / 1198 | 58.9 / 53.3 / 62.3 | 9.05% | 104.04% |
| E7 | 3 | 1099 / 1194 / 1159 | 86.5 / 59.7 / 61.1 | 11.37% | 112.2% |

El coste de CPU por petición de VM se anotó como aproximadamente 1.0 ms en el régimen rápido frente a 2.2–2.4 ms en E7. Para API se anotó 0.46 ms frente a 0.85–1.0 ms.

## E9 — pendiente

| Experimento | Estado | RPS | p99_ms | Nota |
|---|---|---|---|---|
| E9 por rutas separadas | `TODO_E9` | `TODO_E9` | `TODO_E9` | No se adjuntaron mediciones. No completar con estimaciones. |

## Hipótesis y veredicto observado

| Hipótesis | Veredicto según el anexo | Alcance |
|---|---|---|
| Saturación del disco | Descartada en las muestras disponibles | `%util` máximo 17.6; no demuestra ausencia de toda contención de disco. |
| Reparto desigual del LB | Descartada como explicación del ensayo | 70/59/71 en 200 peticiones. |
| Cuota de Redis | Descartada como límite observado | E5a 1170 frente a 1178 RPS de referencia anotada; Redis usó aproximadamente 24% de su cuota. |
| Cuota del LB | Limitó la ruta `/health` en la campaña lenta; no limitó en la rápida | E2→E3 aumentó alrededor de 23%; E8a→E8b alrededor de 2.8%, con cambio simultáneo de vecinos. No extrapolar entre campañas. |
| Vecinos de la VM | Efecto pequeño en la comparación anotada | E8a/E8b cambian además de cuota del LB y régimen del host. |
| Una réplica de API causa la meseta | No identificada | Con n=1 no se saturó la CPU de VM; E9 quedó pendiente para separar rutas. |
| CPU agregada de la VM | Compatible con el límite en n≥2 de E7 | Idle 9–11% y meseta al aumentar réplicas; consistente con ley de Little, sin probar causalidad por sí sola. |
| Deriva del host | Hallazgo metodológico | La misma configuración observó regímenes muy distintos; comparar A/B solo dentro de campaña. |

## Limitaciones

1. El host cambió de régimen entre campañas con la misma configuración: E1 dio aproximadamente 991 RPS y E8a aproximadamente 2491 RPS. El coste de CPU por petición fue alrededor de dos veces mayor en el régimen lento. La causa externa no se identificó; frecuencia/energía, temperatura o competencia en el host Windows son hipótesis.
2. No mezclar valores absolutos entre campañas como si fueran una comparación controlada.
3. `load.mjs` como generador local limitaba alrededor de 600 RPS; sus resultados de campaña no son intercambiables con wrk.
4. Comparar únicamente pares A/B ejecutados de forma contigua dentro de la misma campaña y conservar todas las repeticiones.
5. E9 sigue `TODO_E9` hasta ejecutar y guardar sus salidas.
6. El anexo no conserva todos los comandos de preparación de límites CPU ni todos los archivos crudos. Los comandos wrk de medición se listan en `EXPERIMENTOS.md`; no se reconstruyen comandos de configuración que no estén documentados.
