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

## Resultados medidos: escalado y cuello de botella

El anexo de mediciones registra tres campañas con regímenes distintos del host. El detalle de método, datos de cada repetición, hipótesis y limitaciones está en `docs/ESCALABILIDAD_WRK.md`. La tabla conserva los valores suministrados y marca datos faltantes como `N/D`.

| Campaña / ensayo | Configuración y ruta | n API | RPS | p99 (ms) | Lectura permitida |
|---|---|---:|---|---|---|
| 1, E1 | LB 0.5 CPU, `/api/status` | 3 | 983 / 992 / 997 | 102.8 / 84.2 / 85.4 | Régimen lento. |
| 1, E2 | LB 0.5 CPU, `/health` | 3 | 1365 / 1338 / 1353 | 59.95 / 58.28 / 60.38 | Ruta liviana. |
| 1, E3 | LB 1.5 CPU, `/health` | 3 | 1643 / 1696 / N/D | 36.94 / 33.51 / 41.79 | Falta el tercer RPS. |
| 1, E4 | LB 1.5 CPU, `/api/status` | 1 / 2 / 3 | 892/523/674 · 1024/1060/1058 · 985/1012/976 | 76.5/149.5/118.6 · 107.1/75.5/65.3 · 112.8/78.4/77.2 | Tres repeticiones por escala. |
| 1, E5a / E5b | Redis 0.5 / 1.5 CPU | 3 | 1170 / 1188/1175/1171 | 60.58 / 56.0/52.1/56.5 | La cuota de Redis no fue el límite observado. |
| 2, E6a | c=25, `/api/status` | 3 | 2553 | 26.65 | Una medición anotada. |
| 2, E6b | c=50 / c=100 | 3 | 2587/2689/2652 · 2868/2607/2653 | 51.8/43.9/46.4 · 76.0/81.4/78.4 | p99 aumentó con concurrencia; la media también. |
| 2, E8a / E8b | LB 0.5 / 1.5 CPU | 3 | 2485/2451/2535 · 2587/2531/2564 | 24.8/24.3/24.6 · 22.8/21.9/22.0 | A/B rápido; no mezclar con campaña 1. |
| 3, E7 | cambio de escala de API | 1 / 2 / 3 | 564/1001/881 · 1218/1252/1198 · 1099/1194/1159 | 120.1/105.0/111.3 · 58.9/53.3/62.3 · 86.5/59.7/61.1 | Host volvió al régimen lento; CPU VM casi saturada desde n=2. |
| E9 | Rutas separadas | — | `TODO_E9` | `TODO_E9` | Pendiente de medir. |

En el anexo, disco y distribución del balanceador se descartan como explicaciones observadas; la cuota Redis tampoco limitó el resultado. La cuota del LB aumentó `/health` cerca de 23% en la campaña lenta, mientras que E8a/E8b cambiaron cerca de 2.8% en campaña rápida y con vecinos detenidos. Con n≥2 en E7 la CPU agregada de VM quedó casi saturada; esto es compatible con la meseta, pero no identifica por sí solo una causa. E9 no se ejecutó. La causa del cambio de régimen del host no se identificó.

El host midió aproximadamente 991 RPS en E1 y 2491 en E8a con configuración comparable; el coste de CPU por petición anotado fue cerca de 2 veces mayor en el régimen lento. Frecuencia/energía, temperatura y competencia de procesos Windows son hipótesis, no resultados. Por tanto, los valores absolutos de campañas distintas no se comparan como una prueba A/B controlada. Los resultados de repetición completos y las limitaciones están en `docs/ESCALABILIDAD_WRK.md`.
