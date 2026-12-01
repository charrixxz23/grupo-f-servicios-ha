# Procesos, hilos, cgroups y almacenamiento

## Procesos e hilos (Módulo I)

Nginx usa un master y un worker (`worker_processes 1`): LB tiene cuota de 0.5 CPU y assets 0.25 CPU. Node usa `API_WORKERS=1` por defecto (un proceso/event loop por contenedor); valores mayores activan cluster. Cada proceso usa `UV_THREADPOOL_SIZE=4`; el total de hilos depende también del runtime y controladores. Redis mantiene un event loop principal y threads auxiliares de I/O/BIO (`--io-threads 2`). MySQL usa mysqld, threads InnoDB y threads adicionales por conexiones. Los conteos varían con la versión y actividad.

La captura 04 observó mysqld como PID 1, 56 hilos y Group Replication single-primary. MySQL declara max_connections=60 y buffer pool=512M bajo memory.max=1536 MiB. Cada pool de API puede abrir hasta 12 conexiones; el presupuesto de la captura de entorno es 46 frente al máximo 60. Si aumenta API_WORKERS, vuelva a calcular conexiones potenciales.

Use `ps -eLf`, `ps -L -p PID`, `top -H -p PID`, `/proc/PID/task` y `docker top`; los namespaces limitan lo visible dentro del contenedor.

## cgroups v2 (Módulo II)

`cpu.max` expresa cuota/período; `memory.max` limita memoria; `memory.high` inicia reclaim/throttling; `pids.max` limita tareas. `memory.current`, `pids.current`, `cpu.stat`, `memory.events` y `memory.pressure` exponen el estado observado. `scripts/kernel_audit.sh` lee el cgroup efectivo y lo contrasta con Docker.

### Protección OOM y medición real de memoria

La prioridad declarada es MySQL (-500), balanceador/Sentinel (-200), API (+250), Redis (+300/+350) y assets (+400). oom_score_adj modifica la preferencia del OOM global; no impide que memory.max provoque un OOM dentro del cgroup.

La captura 09 sí verificó memory.high: 100663296 bytes (96 MiB), por debajo de memory.max=134217728 (128 MiB). En el Redis descartable bajo presión aumentaron events_high (8609→21721→22609) y PSI some10 (34.87→84.08) / full10 (26.14→75.53). events_max, oom y oom_kill quedaron en cero. El p99 alcanzó 941.567 ms y la repetición 2 tuvo un error.

La captura 10 prueba una condición distinta: memory.high=max y memory.max=128 MiB. El kernel registró en dmesg la terminación de procesos redis-server por OOM. Después del kill, los contadores quedaron no disponibles y hubo un error. No se atribuye a memory.high esa muerte.

Ambas pruebas se ejecutaron en `redis-pressure`, con volumen descartable limpio (0 claves y memoria inicial 1.01M), no sobre el servicio Redis con datos del stack. PSI y memory.events corresponden al cgroup de prueba. WSL puede restringir la visibilidad de mensajes globales del kernel.

## Memoria, filesystem y E/S (Módulo III)

Overlayfs aloja capas efímeras; named volumes guardan datos de MySQL/Redis y sobreviven a compose down. Page cache puede evitar lecturas físicas repetidas. `df -hT`, `df -i`, `free -h`, `iostat` y `pidstat` describen el host WSL/VM; no atribuyen inequívocamente E/S a un volumen de Docker.

La captura 06 muestra volúmenes nombrados y solicitudes de assets HTTP 200, con Cached sin cambio tras cinco lecturas. La captura 08b registra await/%util durante la campaña limpia de escala. La medición por contenedor bajo escrituras (captura 07) está **pendiente de medir**. Para nuevas pruebas de almacenamiento, prefiera el filesystem Linux nativo de WSL; documente el dispositivo y ubicación del checkout.

## PS1 para capturas

```bash
export PS1='\[\e[1;36m\][UTP-HA | WSL2 | \u | \D{%H:%M:%S}]\[\e[0m\]:\[\e[1;33m\]\w\[\e[0m\]\$ '
```
