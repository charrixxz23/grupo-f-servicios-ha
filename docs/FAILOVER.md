# Failover y recuperación

## Resultados observados

| Escenario | MTTR estimado | Sondeos | Resultado |
|---|---:|---:|---|
| API, caída de una réplica | 3299 ms | 16/16, 0 errores | Las réplicas restantes atendieron el sondeo. |
| Redis, pausa del primario | 8858 ms | 34/34, 0 errores | Sentinel cambió el master de .4 a .6; el valor de caché se preservó. |
| MySQL corrida 1: mysql1 se detiene y mysql3 asume | 6320 ms | 16/17, 1 HTTP 000 | Timeout de cliente de aproximadamente 4 s durante la elección. |
| MySQL corrida 2: mysql3 se detiene y mysql1 asume | 5281 ms | 25/25, 0 errores | Primario mysql1; integridad validada. |

Los valores corresponden a resultados de ronda 3, no a revalidaciones históricas anteriores guardadas en otros artefactos.

## API

Con tres réplicas, Nginx pasivo deja de enviar tráfico a la instancia que falla y sigue usando las restantes. `/health/ready` incluye dependencias y puede responder 503 mientras una está caída. Las corridas actuales de `falla.sh app` registraron 16 sondeos exitosos y cero errores. No confundir esto con el resultado de otra campaña o duración.

## Redis

Tres Sentinels usan quórum 2. IORedis redescubre el master mediante el nombre lógico; la aplicación usa Redis como best-effort y requiere SQL para confirmar una escritura HTTP 201. El ensayo de pausa del primario registró MTTR estimado 8858 ms, 34 éxitos, cero errores, promoción .4→.6 y preservación del valor comprobada en una réplica. Pause no equivale a crash ni a pérdida simultánea de nodos. El ensayo con Redis descartable de memoria es independiente del failover del Redis del stack.

## MySQL e integridad

Group Replication opera con tres miembros y mayoría de dos. En la corrida 1, mysql1 se detuvo y mysql3 asumió: MTTR 6320 ms, un HTTP 000 entre 17 muestras, 16 escrituras confirmadas y 18 filas persistidas. En la corrida 2, mysql3 se detuvo y mysql1 asumió: MTTR 5281 ms, 25 muestras exitosas, 25 confirmadas y 26 persistidas.

Las escrituras adicionales pudieron persistirse aunque el cliente recibiera timeout o mientras el monitor terminaba. El criterio es que todas las confirmadas estén persistidas: `confirmed_missing=0`, es decir, confirmadas ⊆ persistidas. No se requiere que los conteos confirmados y persistidos sean iguales. Estos resultados no bastan para afirmar RPO cero ante todos los tipos de partición o fallo.

## MTTR, indisponibilidad y restauración

`estimated_mttr_ms` mide el ciclo registrado por el script desde la acción de fallo, pasando por elección/espera, hasta la condición de recuperación y restauración. **No equivale al tiempo de indisponibilidad visto por el cliente.** Para ese impacto use el conteo de errores del sondeo y sus códigos HTTP. Por eso el MTTR de una corrida puede ser varios segundos aunque el sondeo no registre errores, como en API y Redis.

El script intenta restaurar los servicios al salir. Confirme el estado con `docker compose ps`, `/api/status`, `SENTINEL master ha-cache` y `performance_schema.replication_group_members`. Preserve CSV/logs y no borre volúmenes durante el diagnóstico.
