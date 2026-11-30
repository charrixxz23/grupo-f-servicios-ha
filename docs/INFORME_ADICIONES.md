## Hipótesis y diseño experimental

Las siguientes hipótesis se deben contrastar con corridas repetidas y artefactos conservados en `results/`; no se consideran resultados de este documento:

- **H1 — Escalado horizontal y cuello de botella:** al aumentar API de una a tres réplicas, cambiarán RPS y p99; los datos de CPU, throttling, conexiones MySQL/Redis y E/S permitirán describir qué recurso se mantuvo compartido, sin atribuir causalidad solo por correlación.
- **H2 — `memory.high` y `memory.max`:** la presión por encima de `memory.high` puede activar reclaim/throttling y cambiar p99; alcanzar `memory.max` puede provocar OOM del kernel. La evicción `allkeys-lru` es comportamiento de Redis y debe analizarse separada del OOM del cgroup.
- **H3 — Failover sin errores:** la caída individual de API, Redis o MySQL puede o no conservar 0 HTTP 5xx y 0 respuestas `000`; se mide disponibilidad, MTTR y, para MySQL, consistencia de escrituras observadas.
- **H4 — Presupuesto de recursos antes/después:** limitar CPU, memoria y PIDs podría cambiar throughput y colas frente al override sin límites; se comparan mismas consultas, repeticiones, duración y concurrencia.

Variables independientes: número de réplicas API, presupuesto de recursos, tipo de presión de memoria y modo de inyección (`pause`, `stop`, `kill`). Variables controladas: versión de imágenes, endpoint, datos, duración, concurrencia, red y estado inicial del stack. Métricas: RPS, latencia p99, errores HTTP 5xx, respuestas `000`, MTTR, `cpu.stat` (`nr_throttled`, `throttled_usec`), memoria actual/eventos/PSI, conexiones, `await`/`%util`, `Cached` y conteos de procesos/hilos.

Criterios: al menos tres repeticiones comparables; declarar p99 y RPS junto con duración y concurrencia; distinguir HTTP 5xx de `000`; afirmar memory.high solo si el cgroup registra un límite real inferior a memory.max; declarar OOM solo con evidencia de `memory.events`/Docker; e informar `PENDIENTE DE MEDIR` cuando falte artefacto. Amenazas a la validez: WSL2/Docker Desktop añade virtualización y VHDX; el host comparte CPU, memoria y disco; el loadgen corre en el mismo equipo; `Cached` y `iostat` son observaciones de host y no atribuyen E/S a un contenedor; la configuración de recursos puede afectar nodos con conexiones compartidas.

## Comparación con HA de la industria

Redis Sentinel aporta descubrimiento y elección de primario con réplicas; Redis Cluster reparte particiones de datos y disponibilidad entre shards. El laboratorio no implementa sharding. El servicio administrado ElastiCache Multi-AZ automatiza despliegue y failover en zonas, y aporta redundancia física que este proyecto no tiene.

MySQL Group Replication/InnoDB Cluster gestiona membresía y elección single-primary. En el ecosistema PostgreSQL, Patroni coordina elección y failover con un DCS; RDS/Aurora Multi-AZ ofrece operación administrada y redundancia entre zonas, con comportamiento y garantías que dependen de la configuración contratada.

Nginx realiza balanceo HTTP en el host local y reintentos pasivos; HAProxy puede combinar balanceo con checks de backend, keepalived ofrece IP virtual entre hosts, y los balanceadores cloud integran health checks con redes y zonas. Kubernetes añade probes, `PodDisruptionBudget` y límites cgroup para coordinar workloads, pero esos objetos no reemplazan replicación y persistencia de datos.

El laboratorio ejecuta todos los componentes en **un solo host físico/VM**. Tres contenedores no equivalen a tres dominios de falla independientes: la pérdida del host, WSL o Docker Engine elimina todas las réplicas a la vez. Las comparaciones describen patrones, no equivalencia de SLA, durabilidad o disponibilidad con servicios empresariales.
