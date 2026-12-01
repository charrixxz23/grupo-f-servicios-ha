# Failover y recuperación

## Resultados observados

| Escenario | MTTR estimado | Sondeos | Resultado |
|---|---:|---:|---|
| API, caída de una réplica | 3299 ms | 16/16, 0 errores | Las réplicas restantes atendieron el sondeo. |
| Redis, pausa del primario | 8858 ms | 34/34, 0 errores | Sentinel cambió el master de .4 a .6; el valor de caché se preservó. |
| MySQL corrida 1: mysql1 se detiene y mysql3 asume | 6320 ms | 16/17, 1 HTTP 000 | Timeout de cliente de aproximadamente 4 s durante la elección. |
| MySQL corrida 2: mysql3 se detiene y mysql1 asume | 5281 ms | 25/25, 0 errores | Primario mysql1; integridad validada. |

Los valores corresponden a resultados de ronda 3, no a revalidaciones históricas anteriores guardadas en otros artefactos.

## API y secuencia de escenarios

Con tres réplicas, Nginx pasivo deja de enviar tráfico a la instancia que falla y sigue usando las restantes. `GET /health/ready` incluye dependencias y puede responder 503 mientras una está caída. La corrida de ronda 3 de `falla.sh app` registró 16 sondeos exitosos y cero errores.

El modo `falla.sh todo` ejecuta los escenarios de aplicación, Redis y MySQL secuencialmente, con ambas sondas en paralelo durante 150 s por escenario. Mide `/health/ready` y `GET /api/records/sondeo-ha`; para la ruta de usuario acepta `--ok-codes 200,404`, pues un 404 confirma que la ruta respondió, mientras 5xx y `000` cuentan como error. El resumen CSV reúne disponibilidad, códigos HTTP, recuperación, MTTR e integridad. El script registra la primera falla y el primer bloque de tres éxitos consecutivos; el MTTR de la sonda se calcula entre esos hitos. Revise las filas por escenario/sonda y los CSV crudos.

## Redis

Tres Sentinels usan quórum 2 y `down-after-milliseconds=2000`. Reducir ese intervalo podría acelerar detección, pero también elevar falsos positivos ante pausas de CPU/red. IORedis redescubre el master por el nombre lógico. La escritura de caché espera acuses de dos réplicas con `WAIT 2 1500`. `POST /api/records` conserva el contrato HTTP y trata Redis como best-effort con timeout configurable por `REDIS_WRITE_TIMEOUT_MS` (200 ms por defecto); SQL sigue siendo requisito para devolver 201. `falla.sh redis --modo pause|stop|kill` distingue congelación sin RST de detención o señal fatal: pause no equivale a crash.

El ensayo de pausa del primario registró MTTR estimado 8858 ms, 34 éxitos y cero errores; Sentinel promovió .4→.6 y el valor de prueba se preservó en una réplica. El ejercicio de memoria con Redis descartable es independiente del failover del Redis del stack.

## MySQL e integridad

Group Replication opera con tres miembros y mayoría de dos. Cada API descubre el primario consultando `read_only` en los tres nombres DNS de servicio y actualiza su pool al vencer la caché de 2 s o ante un fallo de conexión. La API usa IDs estables para que los POST puedan reconciliarse después de una respuesta ambigua.

En la corrida 1, mysql1 se detuvo y mysql3 asumió: MTTR 6320 ms, un HTTP 000 entre 17 muestras, 16 escrituras confirmadas y 18 filas persistidas. El CSV muestra 16 respuestas HTTP 201 y luego un timeout; el log termina con `integrity_match=false` porque esa ejecución usó el criterio anterior de igualdad de conteos. La comparación posterior por IDs confirmó que las escrituras 1–16 estaban todas presentes. La escritura 17 tuvo timeout de cliente y la 18 seguía en vuelo al finalizar el monitor; ambas se escribieron, pero no fueron confirmadas al cliente. Por tanto, la reconciliación por IDs da `confirmed_missing=0`.

En la corrida 2, mysql3 se detuvo y mysql1 asumió: MTTR 5281 ms, 25 muestras exitosas, 25 escrituras confirmadas y 26 filas persistidas. Las filas persistidas adicionales no implican pérdida; pueden corresponder a operaciones cuyo cliente agotó el tiempo o que seguían en vuelo. El criterio correcto es que todas las confirmadas estén persistidas (confirmadas ⊆ persistidas, `confirmed_missing=0`), no que los conteos sean iguales. InnoDB Cluster requiere mayoría y evita que un miembro aislado se elija como primario sin quórum, pero la elección y recuperación de clientes aún pueden dejar transacciones fallidas o ambiguas. Estos ensayos no justifican afirmar RPO cero sin una garantía que cubra commits durables y su confirmación al cliente.

## MTTR, indisponibilidad y restauración

`estimated_mttr_ms` mide el ciclo registrado por el script desde la acción de fallo, pasando por elección/espera, hasta la condición de recuperación y restauración. No equivale al tiempo de indisponibilidad visto por el cliente; para ese impacto use los errores y códigos HTTP de los sondeos. Por eso el MTTR puede ser de varios segundos aunque el sondeo no registre errores, como ocurrió en API y Redis.

El script intenta restaurar los servicios al salir. Confirme el estado con `docker compose ps`, `/api/status`, `SENTINEL master ha-cache` y `performance_schema.replication_group_members`. Preserve CSV/logs y no borre volúmenes durante el diagnóstico.
