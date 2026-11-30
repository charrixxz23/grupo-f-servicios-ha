#!/usr/bin/env python3
"""Resume medidas existentes de load.sh sin atribuir causalidad ni borrar atípicos."""
import csv
import glob
import json
import os
import statistics
from datetime import datetime


def emit(title, rows):
    print(f"\n{title}")
    for row in rows:
        print(" | ".join(str(item) for item in row))


def numeric(value):
    try:
        result = float(value)
        return result if result >= 0 else None
    except (TypeError, ValueError):
        return None


# Los contadores cpu.stat son acumulados. Calculamos el delta del primer al
# último dato de cada corrida/servicio y una tasa usando sus timestamps.
throttle_rows = []
for path in sorted(glob.glob("results/raw/*_cgroups.csv")):
    samples = {}
    with open(path, newline="", encoding="utf-8") as source:
        for row in csv.DictReader(source):
            service = row.get("container", "")
            nr = numeric(row.get("nr_throttled"))
            usec = numeric(row.get("throttled_usec"))
            if not service or nr is None or usec is None:
                continue
            try:
                stamp = datetime.fromisoformat(row["timestamp"]).timestamp()
            except (KeyError, ValueError, TypeError):
                stamp = None
            samples.setdefault(service, []).append((stamp, nr, usec))
    for service, values in sorted(samples.items()):
        first, last = values[0], values[-1]
        delta_nr, delta_usec = last[1] - first[1], last[2] - first[2]
        elapsed = (last[0] - first[0]) if first[0] is not None and last[0] is not None else None
        if delta_nr < 0 or delta_usec < 0:
            continue
        rate_nr = round(delta_nr / elapsed, 3) if elapsed and elapsed > 0 else "N/D"
        rate_usec = round(delta_usec / elapsed, 3) if elapsed and elapsed > 0 else "N/D"
        throttle_rows.append((os.path.basename(path), service, delta_nr, delta_usec,
                              rate_nr, rate_usec, round(elapsed, 1) if elapsed and elapsed > 0 else "N/D"))
emit("CPU throttling por corrida/servicio (delta primero-último; contadores acumulados)",
     [("archivo", "servicio", "delta nr_throttled", "delta throttled_usec", "nr/s", "usec/s", "segundos")] + throttle_rows)


# Estadística por grupo y retención visible de cada réplica, incluidos atípicos.
loads = []
for path in sorted(glob.glob("results/raw/*.json")):
    try:
        with open(path, encoding="utf-8") as source:
            data = json.load(source)
        replicas, rps, p99 = data.get("replicas"), numeric(data.get("rps")), numeric(data.get("p99_ms"))
        if replicas is not None and rps is not None and p99 is not None:
            loads.append({"replicas": int(replicas), "rps": rps, "p99": p99,
                          "file": os.path.basename(path)})
    except (OSError, ValueError, TypeError):
        continue
groups = {}
for item in loads:
    groups.setdefault(item["replicas"], []).append(item)
load_rows = []
for replicas, items in sorted(groups.items()):
    med_rps = statistics.median(x["rps"] for x in items)
    med_p99 = statistics.median(x["p99"] for x in items)
    mean_rps = statistics.mean(x["rps"] for x in items)
    mean_p99 = statistics.mean(x["p99"] for x in items)
    for item in items:
        dev_rps = abs(item["rps"] - med_rps) / abs(med_rps) if med_rps else 0
        dev_p99 = abs(item["p99"] - med_p99) / abs(med_p99) if med_p99 else 0
        flags = []
        if dev_rps > 0.30:
            flags.append("RPS>30%")
        if dev_p99 > 0.30:
            flags.append("p99>30%")
        load_rows.append((replicas, item["file"], item["rps"], item["p99"],
                          round(dev_rps * 100, 1), round(dev_p99 * 100, 1),
                          ";".join(flags) if flags else "no", "incluida"))
    load_rows.append((replicas, "RESUMEN", round(mean_rps, 2), round(mean_p99, 2),
                      "mediana RPS=" + str(round(med_rps, 2)),
                      "mediana p99=" + str(round(med_p99, 2)), "", f"n={len(items)}"))
emit("Carga por réplicas: media y mediana; outlier si |valor-mediana|/mediana > 30% (no se excluye)",
     [("réplicas", "archivo", "RPS/media RPS", "p99_ms/media p99", "%desv RPS", "%desv p99", "atípico", "tratamiento")] + load_rows)


# iostat -dx moderno: parsear cada bloque por cabecera, ignorar el primero
# (promedio desde el arranque) y usar r_await/w_await en vez de await agregado.
disk_samples = {}
for path in sorted(glob.glob("results/raw/*_iostat.log")):
    try:
        with open(path, encoding="utf-8", errors="replace") as source:
            lines = [line.split() for line in source if line.strip()]
        header = None
        block_number = -1
        for row in lines:
            if "Device" in row and "%util" in row and ("r_await" in row or "await" in row):
                header = row
                block_number += 1
                continue
            if header is None or block_number < 1 or len(row) <= len(header) - 1:
                continue
            # Saltar líneas de cabecera del sistema y filas no numéricas.
            dev_index = header.index("Device")
            if len(row) <= dev_index or not row[dev_index][0].isalpha():
                continue
            if not all(numeric(row[header.index(col)]) is not None
                       for col in ("%util",) if col in header):
                continue
            device = row[dev_index]
            util = numeric(row[header.index("%util")])
            read_await = numeric(row[header.index("r_await")]) if "r_await" in header else None
            write_await = numeric(row[header.index("w_await")]) if "w_await" in header else None
            # Compatibilidad con sysstat antiguo que solo expone await.
            legacy_await = numeric(row[header.index("await")]) if "await" in header else None
            if util is None:
                continue
            bucket = disk_samples.setdefault((os.path.basename(path), device), {"r": [], "w": [], "util": [], "legacy": []})
            if read_await is not None:
                bucket["r"].append(read_await)
            if write_await is not None:
                bucket["w"].append(write_await)
            if legacy_await is not None:
                bucket["legacy"].append(legacy_await)
            bucket["util"].append(util)
    except OSError:
        continue
disk_rows = []
for (filename, device), values in sorted(disk_samples.items()):
    def pair(name):
        items = values[name]
        return (round(statistics.mean(items), 3), round(max(items), 3)) if items else ("N/D", "N/D")
    r_mean, r_max = pair("r")
    w_mean, w_max = pair("w")
    if r_mean == "N/D" and w_mean == "N/D":
        r_mean, r_max = pair("legacy")
    u_mean, u_max = pair("util")
    disk_rows.append((filename, device, r_mean, r_max, w_mean, w_max, u_mean, u_max))
emit("iostat -dx: promedio/máximo por dispositivo; bloque inicial excluido", [
    ("archivo", "dispositivo", "r_await media ms", "r_await max ms", "w_await media ms", "w_await max ms", "%util medio", "%util max")
] + disk_rows)

if not throttle_rows and not loads and not disk_rows:
    print("Sin artefactos compatibles; ejecute load.sh antes de analizar.")
