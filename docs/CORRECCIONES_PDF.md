# Correcciones accionables para la versión PDF

Nota histórica de trabajo: las leyendas de las figuras 5 y 6 ya se corrigieron en el DOCX y el PDF finales de la ronda 3. Se conserva solo como registro de la revisión. Al inspeccionar las leyendas y las imágenes incrustadas del DOCX, se encontró que las figuras 5 y 6 no coinciden con sus pies de figura.

## Figura 5 — evidencia OOM con leyenda de `memory.high`

- **Leyenda actual:** “Figura 5. Prueba controlada de presión: muestra el p99 y la limitación memory.high=max.”
- **Qué muestra la imagen actual:** salida con contadores `oom`/`oom_kill` seguida por `docker compose ps` de los servicios después de una prueba OOM. No muestra una prueba de p99 ni la aplicación de `memory.high`.
- **Corrección:** reemplazar la imagen por la captura **10** de `evidence/capturas/GUIA_CAPTURAS.md`, `evidence/capturas/10_redis_oom_dmesg.png`, tomada tras una ejecución real de `bash scripts/memory_pressure.sh redis-oom`. La captura debe mostrar `OOMKilled`, el límite/eventos y el mensaje de `dmesg` o el aviso de acceso restringido. Si no se pudo leer dmesg, conservar ese aviso y describir la limitación.
- **Pie sugerido:** “Figura 5. Eventos OOM y estado del contenedor Redis descartable; el acceso a dmesg depende de los permisos de WSL2.”
- La prueba de `memory.high` real es otra evidencia y debe sustituir el material de p99 solo si el modo `redis-high` consigue fijar y releer `memory.high < memory.max`; corresponde a `evidence/capturas/09_redis_memory_high.png`. Si no lo logra, presentar el bloqueo como pendiente, sin titularlo prueba validada.

## Figura 6 — `pidstat` sin procesos observables

- **Leyenda actual:** “Figura 6. Registro de eventos OOM y estado saludable de los servicios principales.”
- **Qué muestra la imagen actual:** el comando `pidstat -d 1 3` ejecutado desde Ubuntu WSL2. Las filas de las tres muestras y `Average` no listan procesos, por lo que la captura no evidencia E/S de MySQL o Redis.
- **Causa que debe explicarse:** con Docker Desktop los procesos de los contenedores pertenecen a otro entorno/espacio de PID; el `pidstat` de WSL no necesariamente los ve. La ausencia de filas no significa E/S cero dentro de los contenedores.
- **Corrección:** reemplazar la imagen por la captura **07** de la guía, `evidence/capturas/07_io_por_contenedor.png`, generada por `bash scripts/io_audit.sh --escritura`. El script envía hasta 2000 POST de prueba y compara los contadores reales `/proc/1/io` e `io.stat` antes y después para mysql1–mysql3, redis-primary y redis-replica1. Si no puede leer alguno, conserva el error y no inventa ceros.
- **Pie sugerido:** “Figura 6. Deltas observados de E/S en los cgroups y PID 1 de los contenedores durante escrituras HTTP; no equivalen a atribución física exclusiva del disco.”

## Texto técnico que falta o conviene consolidar

1. **Hipótesis y diseño experimental:** usar la sección “Hipótesis y diseño experimental” de `docs/INFORME_ADICIONES.md`. Insertarla al final de la sección metodológica del informe, después de explicar variables, carga y criterios, y antes de presentar los resultados de escalado. Mantener la advertencia de que una correlación no identifica causalidad.
2. **Comparación con HA de la industria:** usar “Comparación con HA de la industria” del mismo archivo. Insertarla en análisis/discusión, después de explicar Redis Sentinel, MySQL Group Replication y el balanceador del laboratorio, y antes de conclusiones. Conservar la limitación de que todos los contenedores comparten un solo host.
3. **Resultados wrk y cuello de botella:** usar “Resultados medidos: escalado y cuello de botella” de `docs/INFORME_ADICIONES.md` y las tablas detalladas de `docs/ESCALABILIDAD_WRK.md` en la sección de resultados. Mantener `N/D` para datos faltantes y `TODO_E9` hasta medirlo; no mezclar campañas de distinto régimen del host.

## Portada y archivo de entrega

- El DOCX actual presenta seis integrantes en la portada. El enunciado solicita un informe individual con el nombre del autor: cada integrante debe preparar/entregar su versión individual y destacar su propio nombre como autor, en lugar de entregar una portada grupal como si fuera individual.
- Exportar la versión final a **PDF de 12 a 20 páginas**, incluyendo portada e índice según indique el profesor.
- Nombre requerido: `Apellido_Nombre_Proyecto.pdf` (por ejemplo, sustituir ambos campos por los datos del autor que entrega). Comprobar el conteo final de páginas después de exportar.
- Antes de enviar, actualizar las leyendas 5 y 6, revisar que la numeración y las referencias del texto coincidan y comprobar que las capturas nuevas se lean completas, con prompt y hora visibles.
