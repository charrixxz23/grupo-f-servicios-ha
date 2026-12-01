# Procesos, hilos, cgroups y almacenamiento

## Procesos e hilos (Módulo I)

Nginx usa un master y un worker (`worker_processes 1`): el LB tiene cuota de 0.5 CPU y assets 0.25 CPU, aunque WSL informe tres CPU visibles. Crear workers según el host podría sobreasignar procesos frente a la cuota del contenedor. Node usa `API_WORKERS=1` por defecto (un proceso y un event loop por contenedor); valores 2–8 activan `cluster`, con ese número de procesos y un event loop por proceso. Cada proceso tiene el pool de libuv fijado por `UV_THREADPOOL_SIZE=4`; el total de hilos depende además de libuv, el runtime, TLS y los controladores, y debe auditarse con `process_audit.sh api`. Redis ejecuta un event loop principal y threads auxiliares de I/O/BIO; `--io-threads 2` está declarado. MySQL usa un proceso `mysqld`, threads InnoDB fijos y threads adicionales según conexiones. Conteos reales cambian por versión, imagen y actividad: no son valores codificados en el informe.

MySQL declara `--max-connections=60` y `--innodb-buffer-pool-size=512M` dentro de un límite de 1536 MiB; el buffer deja espacio para conexiones, Group Replication y memoria del proceso. El pool API permite hasta 12 conexiones por proceso. Con una instancia API por contenedor y tres réplicas, son 36 conexiones potenciales, quedando margen administrativo/replicación. Si aumenta `API_WORKERS`, cada worker crea su propio pool: ajuste la concurrencia de carga y revise el total frente a 60 antes de medir.

En WSL, use `ps -eLf`, `ps -L -p PID`, `top -H -p PID`, `ls /proc/PID/task`; dentro de un contenedor, inspeccione PID 1 y `docker top`. El namespace de PID limita lo visible en cada contenedor, mientras Docker Desktop muestra los PID del host de VM.

## cgroups v2 (Módulo II)

En cgroup v2: `cpu.max` expresa cuota/período; `memory.max` limita memoria; `memory.high` inicia reclamación/throttling; `pids.max` limita tareas; `memory.current`, `pids.current`, `cpu.stat`, `memory.events` y `memory.pressure` exponen estado. `scripts/kernel_audit.sh servicio` lee los valores efectivos del cgroup raíz del contenedor y los compara con `docker inspect`. La plataforma puede montar un cgroup namespace privado. Confirme que los archivos existen; no infiera el límite desde la configuración declarada.

### Protección OOM por servicio

La prioridad declarada es MySQL (`-500`), balanceador y Sentinel (`-200`), API (`+250`), Redis (`+300/+350`) y assets (`+400`). El valor negativo reduce la probabilidad relativa de selección en un OOM global del host; no es inmunidad. En un OOM de cgroup por `memory.max`, la competencia ocurre dentro de ese cgroup y `oom_score_adj` no evita que el kernel mate un proceso del grupo.

Los límites Compose suman aproximadamente 7.75 GiB (7936 MiB) para los servicios principales, frente a un presupuesto WSL anotado de aproximadamente 5.8 GiB. Son máximos concurrentes, no memoria residente garantizada; planifique el ensayo en función de `memory.current`, `free -h` y `memory.events`, y evite ejecutar a la vez cargas de memoria fuera del stack.

Los modos `redis-high`/`redis-oom` operan sobre `redis-pressure`, instancia Redis descartable en la red backend y sin volumen persistente. `REDIS_MAXMEMORY` con política `allkeys-lru` prueba evicción interna de Redis; memory.max/OOM es una acción del kernel sobre el cgroup. La evicción puede ocurrir antes del OOM y no equivale a él. El modo `redis-high` aborta si no consigue leer un `memory.high` numérico menor que `memory.max`; algunas configuraciones Docker Desktop montan el cgroup de solo lectura. En ese caso la medición queda pendiente, sin atribuir memory-reservation a `memory.high`.

PSI y `memory.events` se deben leer en el mismo cgroup al que se aplica la presión. WSL2 puede ocultar registros del kernel anfitrión y su PSI puede reflejar actividad agregada de la VM.

## Memoria, filesystem y E/S (Módulo III)

El overlayfs aloja capas de imagen y sistema efímero del contenedor; los named volumes guardan `/var/lib/mysql` y `/data` de Redis y sobreviven a `compose down`. Page Cache acelera archivos de assets; una lectura posterior puede no producir acceso físico. `df -hT`, `df -i`, `free -h`, `/proc/meminfo`, `iostat -dx` y `pidstat -d` describen filesystem, memoria y E/S. En Docker Desktop, el I/O visto por WSL puede incluir VHDX y el mount de OneDrive/NTFS; anote ese límite al interpretar `%util` y `await`.

### Planificador de E/S elegido y ubicación de cada volumen

`scripts/io_audit.sh` registra `lsblk`, montajes ext4/9p/overlay, espacio e inodos, memoria, planificadores de bloque disponibles, rutas Docker de los volúmenes y `Cached` antes/después de solicitudes a assets. Las cifras de este equipo están **PENDIENTES DE MEDIR** hasta ejecutar el script y conservar el log. Para experimentos de disco se recomienda ubicar el checkout en el filesystem Linux nativo de WSL (por ejemplo `~/...`), no bajo `/mnt/c` ni OneDrive; el VHDX puede agregar otra capa de caché/latencia. MySQL y Redis conservan volúmenes nombrados separados por miembro para evitar mezclar su persistencia; en producción, asigne almacenamiento con aislamiento y política de respaldo según cada servicio. El valor entre corchetes en `queue/scheduler` identifica el planificador activo observado; no se fija uno sin medir el kernel y el dispositivo del entorno.

## PS1 para capturas

```bash
export PS1='\[\e[1;36m\][UTP-HA | WSL2 | \u]\[\e[0m\]:\[\e[1;33m\]\w\[\e[0m\]\$ '
```

La ruta del proyecto incluye espacios y tildes; use comillas al cambiar de directorio.
