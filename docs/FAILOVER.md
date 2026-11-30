# Failover y recuperación

## API

Escala a 3 API, inicia `sondeo.sh` y ejecuta `falla.sh app`. Docker detiene una instancia; Nginx pasivo la retira al observar fallas y continúa con las restantes. Use `bash scripts/sondeo.sh 60 0.2 /health/ready`: el valor predeterminado revisa Redis y MySQL, y el CSV conserva HTTP 5xx y `000` para el resumen de consola. El sondeo de readiness y las escrituras de prueba no son equivalentes: revise ambos CSV.

## Redis

Tres Sentinels con quórum 2 usan `down-after-milliseconds=2000` como valor que se debe medir; reducirlo podría acelerar detección y también elevar falsos positivos ante pausas de CPU/red. No se afirma mejora sin ensayo. IORedis redescubre el master usando el nombre lógico. El endpoint de caché espera los acuses de dos réplicas (`WAIT 2 1500`). `POST /api/records` conserva contrato HTTP y trata Redis como best-effort con timeout configurable (`REDIS_WRITE_TIMEOUT_MS`, por defecto 200 ms); SQL sigue siendo requisito para devolver 201. `falla.sh redis --modo pause|stop|kill` compara congelación sin RST con detención o señal fatal; `pause` no equivale a crash. El modo `todo` ejecuta app, Redis y MySQL en secuencia bajo un sondeo común de al menos 360 s y genera un resumen único. Todas las métricas nuevas quedan **PENDIENTES DE MEDIR** hasta ejecutar el script y revisar sus artefactos.

## MySQL

Group Replication con 3 miembros; el grupo conserva mayoría con 2 nodos. Cada API descubre el primario consultando `read_only` en los tres nombres DNS de servicio y actualiza su pool en cuanto vence la caché de 2 s o falla la conexión. InnoDB Cluster evita que un miembro aislado gane solo el primario cuando no alcanza mayoría, pero particiones y recuperación de clientes aún pueden causar transacciones fallidas/ambiguas. La API usa IDs estables para POST repetible. Compare los IDs insertados y recibidos antes/después. No declare RPO cero sin una garantía que cubra commits durables y confirmación al cliente.

## MTTR / restauración

El valor que escribe `falla.sh` es una estimación observacional, con un criterio de recuperación distinto por módulo: API, primer `GET /health` tras detener una réplica; MySQL, primer `POST` exitoso tras detener el primario y verificación de registros; Redis, promoción Sentinel y lectura del valor en el nuevo primario. No equivale al instante exacto en que cada cliente recuperó todas sus operaciones. El trap intenta reponer todos los nodos del stack; confirme estado con `docker compose ps`, `/api/status`, `SENTINEL master ha-cache` y `performance_schema.replication_group_members`. No borre volúmenes. Si el iniciador de DB falla tras una reinicialización, preserve logs y diagnostique antes de repetir.
