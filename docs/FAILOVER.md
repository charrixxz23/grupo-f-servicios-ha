# Failover y recuperación

## API

Escala a 3 API, inicia `sondeo.sh` y ejecuta `falla.sh app`. Docker detiene una instancia; Nginx pasivo la retira al observar fallas y continúa con las restantes. `GET /health/ready` valida MySQL y Redis y puede devolver 503 mientras una dependencia está caída. Por eso `falla.sh todo` mide en paralelo `/health/ready` y `GET /api/records/sondeo-ha`; el endpoint de usuario 404 cuenta como disponibilidad porque la ruta respondió, mientras 5xx y `000` cuentan como error. Sondeos aceptan listas `--ok-codes 200,404`, registran la primera falla y el primer bloque de tres éxitos consecutivos y calculan MTTR desde esos tiempos. Revise las filas por escenario y sonda en `results/failover_todo_*.csv` y los CSV crudos por sonda.

## Redis

Tres Sentinels con quórum 2 usan `down-after-milliseconds=2000` como valor que se debe medir; reducirlo podría acelerar detección y también elevar falsos positivos ante pausas de CPU/red. No se afirma mejora sin ensayo. IORedis redescubre el master usando el nombre lógico. El endpoint de caché espera los acuses de dos réplicas (`WAIT 2 1500`). `POST /api/records` conserva contrato HTTP y trata Redis como best-effort con timeout configurable (`REDIS_WRITE_TIMEOUT_MS`, por defecto 200 ms); SQL sigue siendo requisito para devolver 201. `falla.sh redis --modo pause|stop|kill` compara congelación sin RST con detención o señal fatal; `pause` no equivale a crash. El modo `todo` ejecuta app, Redis y MySQL secuencialmente; cada escenario mantiene ambas sondas en paralelo durante 150 s y agrega totales, 5xx, `000`, recuperación, MTTR y estado de integridad en un CSV único. Las métricas quedan **PENDIENTES DE VERIFICAR POR EL USUARIO**.

## MySQL

Group Replication con 3 miembros; el grupo conserva mayoría con 2 nodos. Cada API descubre el primario consultando `read_only` en los tres nombres DNS de servicio y actualiza su pool en cuanto vence la caché de 2 s o falla la conexión. InnoDB Cluster evita que un miembro aislado gane solo el primario cuando no alcanza mayoría, pero particiones y recuperación de clientes aún pueden causar transacciones fallidas/ambiguas. La API usa IDs estables para POST repetible. Compare los IDs insertados y recibidos antes/después. No declare RPO cero sin una garantía que cubra commits durables y confirmación al cliente.

## MTTR / restauración

El valor que escribe `falla.sh` es una estimación observacional, con un criterio de recuperación distinto por módulo: API, primer `GET /health` tras detener una réplica; MySQL, primer `POST` exitoso tras detener el primario y verificación de registros; Redis, promoción Sentinel y lectura del valor en el nuevo primario. No equivale al instante exacto en que cada cliente recuperó todas sus operaciones. El trap intenta reponer todos los nodos del stack; confirme estado con `docker compose ps`, `/api/status`, `SENTINEL master ha-cache` y `performance_schema.replication_group_members`. No borre volúmenes. Si el iniciador de DB falla tras una reinicialización, preserve logs y diagnostique antes de repetir.
