#!/usr/bin/env python3
"""Resume artefactos reales de load.sh sin atribuir causalidad."""
import csv
import glob
import json
import os
import statistics

def emit(title, rows):
    print(f"\n{title}")
    for row in rows:
        print(" | ".join(str(item) for item in row))

throttle = {}
for path in sorted(glob.glob("results/raw/*_cgroups.csv")):
    with open(path, newline="", encoding="utf-8") as source:
        for row in csv.DictReader(source):
            try:
                bucket = throttle.setdefault(row["container"], {"nr": [], "usec": []})
                bucket["nr"].append(int(row["nr_throttled"]))
                bucket["usec"].append(int(row["throttled_usec"]))
            except (KeyError, ValueError):
                continue
emit("Cgroup CPU throttling (muestras; no implica causa)", [("servicio", "nr_throttled promedio", "throttled_usec promedio")] + [(name, round(statistics.mean(v["nr"]), 2), round(statistics.mean(v["usec"]), 2)) for name, v in sorted(throttle.items()) if v["nr"]])

load_rows = []
for path in sorted(glob.glob("results/raw/*.json")):
    try:
        with open(path, encoding="utf-8") as source:
            data = json.load(source)
        load_rows.append((data.get("replicas"), data.get("rps"), data.get("p99_ms"), os.path.basename(path)))
    except (OSError, ValueError):
        continue
emit("RPS y p99 por réplicas, corrida individual", [("réplicas", "RPS", "p99_ms", "archivo")] + load_rows)

disk_rows = []
for path in sorted(glob.glob("results/raw/*_iostat.log")):
    try:
        with open(path, encoding="utf-8", errors="replace") as source:
            lines = [line.split() for line in source if line.strip()]
        headers = next((row for row in lines if "await" in row and "%util" in row), None)
        if headers:
            ai, ui = headers.index("await"), headers.index("%util")
            for row in lines[lines.index(headers) + 1:]:
                if len(row) > max(ai, ui) and row[0][0].isalpha():
                    disk_rows.append((os.path.basename(path), row[0], row[ai], row[ui]))
    except OSError:
        continue
emit("iostat: await y %util por muestra disponible", [("archivo", "dispositivo", "await", "%util")] + disk_rows)
if not throttle and not load_rows and not disk_rows:
    print("Sin artefactos compatibles; ejecute load.sh antes de analizar.")
