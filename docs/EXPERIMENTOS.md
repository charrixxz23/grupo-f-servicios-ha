# Diseño experimental reproducible

Para reproducir las mediciones del anexo wrk, instale el cliente con `sudo apt install wrk`. Use `wrk -t2 -c25 -d30s --latency URL`, tres repeticiones por condición cuando corresponda y un calentamiento de 8 s tras cada cambio de escala. Tome `mpstat` y `docker stats` a mitad de cada carga. El código de medición escribe sus salidas en `results/raw/`; no sobrescriba datos previos. La descripción y los límites de inferencia están en [ESCALABILIDAD_WRK.md](ESCALABILIDAD_WRK.md).

Antes de comparar, ejecute `scripts/preflight.sh`; mantenga el mismo endpoint, duración, concurrencia y carga de fondo. Ejecute `scripts/scale.sh N` y luego `scripts/load.sh N 3 30s 25` para N=1,2,3. El generador consulta `/api/status`, registra cada latencia observada, HTTP no 2xx y fallos de conexión y escribe JSON/CSV en `results/raw/`; el resumen conserva y agrupa todas las corridas `scale*_rep*.json`. Se validaron tres repeticiones por escala en 10 s y concurrencia 10; use 30 s/25 para una medición académica más larga. El tráfico es real y de una sola máquina, por eso mide el techo del cliente/host compartido y no capacidad de producción.

## Failover

Ejecute `scripts/sondeo.sh 60 0.2` en una terminal, y `scripts/falla.sh app|redis|mysql` en otra. El script de falla envía POST idempotentes a la API, mide estado HTTP/latencia y reinicia el recurso afectado. Guarde CSV y logs. Un ensayo sólo acredita cero errores si todas las solicitudes registradas fueron exitosas y la integridad posterior coincide; la condición de salida del script no basta.

## Presión de memoria

`scripts/memory_pressure.sh high` y `oom` limitan el ejercicio a un contenedor descartable; no operan sobre la base de datos. Compare PSI/eventos antes y durante carga en ese cgroup. En este Docker Desktop, `memory.high` fue `max` y el cgroup no permitió escritura, por lo que la prueba moderada no produjo throttling PSI (`high=0`); reporte esa limitación y la prueba de continuidad/p99 como parcial. La prueba OOM verifica `State.OOMKilled`, conserva `memory.events` y, en este host, pudo leer registros `CONSTRAINT_MEMCG` con `dmesg -T`.

## Variables a reportar

Anote versión Docker/Compose, kernel, cgroup, CPUs/RAM disponibles, versiones de imágenes, carga/duración, número de réplicas, tiempos de calentamiento, cada repetición y toda falla. El cuello de botella sólo se atribuye después de observar CPU throttling, memoria/PSI, conexiones, `await`/`%util` y RPS/p99.

## Campaña wrk E1–E9

Los comandos de medición siguientes son reproducibles a partir de la metodología y condiciones anotadas en el anexo. Ejecute `mkdir -p results/raw` antes; `URL` se sustituye por la URL de la tabla. Entre ensayos conserve el estado documentado, escale con `bash scripts/scale.sh N` cuando cambie n y espere `sleep 8`. El anexo no conserva las órdenes originales que aplicaron cuotas CPU: no se inventa aquí una orden de configuración. Aplique la condición en la configuración Compose correspondiente y verifíquela antes de ejecutar wrk.

| Ensayo | Preparación/condición anotada | Comando de medición |
|---|---|---|
| E1, tres repeticiones | `bash scripts/scale.sh 3`; LB 0.5 CPU; `/api/status` | `for rep in 1 2 3; do wrk -t2 -c25 -d30s --latency http://127.0.0.1:8082/api/status > "results/raw/wrk_E1_rep${rep}.txt"; done` |
| E2, tres repeticiones | API 3; LB 0.5 CPU; `/health` | `for rep in 1 2 3; do wrk -t2 -c25 -d30s --latency http://127.0.0.1:8082/health > "results/raw/wrk_E2_rep${rep}.txt"; done` |
| E3, tres repeticiones | API 3; LB 1.5 CPU; `/health` | `for rep in 1 2 3; do wrk -t2 -c25 -d30s --latency http://127.0.0.1:8082/health > "results/raw/wrk_E3_rep${rep}.txt"; done` |
| E4, n=1/2/3 | LB 1.5 CPU; escale API a 1, 2 o 3 antes de cada grupo | `for rep in 1 2 3; do wrk -t2 -c25 -d30s --latency http://127.0.0.1:8082/api/status > "results/raw/wrk_E4_n${N}_rep${rep}.txt"; done` (sustituir N por 1, 2 y 3; tras cada `scale.sh`, esperar 8 s) |
| E5a | API 3; LB 1.5 CPU; Redis 0.5 CPU; vecinos detenidos | `wrk -t2 -c25 -d30s --latency http://127.0.0.1:8082/api/status > results/raw/wrk_E5a.txt` |
| E5b, tres repeticiones | API 3; Redis 1.5 CPU | `for rep in 1 2 3; do wrk -t2 -c25 -d30s --latency http://127.0.0.1:8082/api/status > "results/raw/wrk_E5b_rep${rep}.txt"; done` |
| E6a | API 3; LB 1.5 CPU; concurrencia 25 | `wrk -t2 -c25 -d30s --latency http://127.0.0.1:8082/api/status > results/raw/wrk_E6a.txt` |
| E6b, c=50 y c=100 | API 3; guardar cada concurrencia por separado | `for rep in 1 2 3; do wrk -t2 -c50 -d30s --latency http://127.0.0.1:8082/api/status > "results/raw/wrk_E6b_c50_rep${rep}.txt"; done`; repetir con `-c100` y `wrk_E6b_c100_rep${rep}.txt` |
| E7, referencia y n=1/2/3 | Guardar referencia n=3; luego escalar y esperar 8 s por escala | `wrk -t2 -c25 -d30s --latency http://127.0.0.1:8082/api/status > results/raw/wrk_E7_ref_ini.txt`; ejecutar tres repeticiones por n y guardarlas como `wrk_E7_nN_rep1.txt`…`rep3.txt` |
| E8a / E8b, tres repeticiones | E8a: LB 0.5 CPU, vecinos activos. E8b: LB 1.5 CPU, vecinos detenidos | Por condición: `for rep in 1 2 3; do wrk -t2 -c25 -d30s --latency http://127.0.0.1:8082/api/status > "results/raw/wrk_E8a_rep${rep}.txt"; done`; sustituir `E8a` por `E8b` para E8b |
| E9 | Separación de rutas; mediciones no adjuntadas | `TODO_E9`; completar solo después de ejecutar y conservar las salidas reales. |

`python3 scripts/resumen_wrk.py` extrae nuevas salidas `results/raw/wrk_*.txt`. La presencia del comando no significa que el ensayo se haya ejecutado. E3 tiene un RPS no registrado y E9 permanece pendiente.
