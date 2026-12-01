#!/usr/bin/env python3
"""Extrae métricas de salidas wrk reales; filas incompletas se conservan como N/D."""
import csv
import glob
import os
import re

OUT_CSV = "results/escalado_wrk.csv"
OUT_MD = "results/escalado_wrk.md"
FIELDS = ["experimento", "n", "rep", "rps", "p99_ms", "latencia_media_ms", "non2xx", "socket_errors", "archivo"]


def read_metric(pattern, text, default="N/D", flags=0):
    match = re.search(pattern, text, flags)
    return match.group(1).strip() if match else default


def parse(path):
    name = os.path.basename(path)
    stem = os.path.splitext(name)[0]
    label = stem.removeprefix("wrk_")
    rep_match = re.search(r"_rep(\d+)$", label)
    rep = rep_match.group(1) if rep_match else "1"
    if rep_match:
        label = label[:rep_match.start()]
    n_match = re.search(r"_n([123])$", label)
    n = n_match.group(1) if n_match else "N/D"
    if n_match:
        label = label[:n_match.start()]
    experiment = label
    known_three_api = {"E1", "E2", "E3", "E5a", "E5b", "E6a", "E6b_c50", "E6b_c100", "E7_ref_ini", "E8a", "E8b"}
    if n == "N/D" and experiment in known_three_api:
        n = "3"
    with open(path, encoding="utf-8", errors="replace") as source:
        text = source.read()
    # El número de réplicas solo se completa para ensayos cuyo n=3 está
    # explícito en el anexo; otros nombres sin n conservan N/D.
    latency = re.search(r"^\s*Latency\s+([0-9.]+)(us|ms|s)\b", text, re.MULTILINE | re.IGNORECASE)
    mean_ms = "N/D"
    if latency:
        value, unit = float(latency.group(1)), latency.group(2).lower()
        mean_ms = value / 1000 if unit == "us" else value * 1000 if unit == "s" else value
    p99_match = re.search(r"^\s*99%\s+([0-9.]+)(us|ms|s)\b", text, re.MULTILINE | re.IGNORECASE)
    p99_ms = "N/D"
    if p99_match:
        value, unit = float(p99_match.group(1)), p99_match.group(2).lower()
        p99_ms = value / 1000 if unit == "us" else value * 1000 if unit == "s" else value
    errors = re.search(r"Non-2xx or 3xx responses:\s*(\d+)", text, re.IGNORECASE)
    socket_parts = re.search(r"Socket errors:\s*connect\s+(\d+),\s*read\s+(\d+),\s*write\s+(\d+),\s*timeout\s+(\d+)", text, re.IGNORECASE)
    socket_errors = sum(map(int, socket_parts.groups())) if socket_parts else "N/D"
    return {
        "experimento": experiment,
        "n": n or "N/D",
        "rep": rep or "1",
        "rps": read_metric(r"Requests/sec:\s*([0-9.]+)", text),
        "p99_ms": p99_ms,
        "latencia_media_ms": mean_ms,
        "non2xx": errors.group(1) if errors else "0",
        "socket_errors": socket_errors,
        "archivo": name,
    }


rows = [parse(path) for path in sorted(glob.glob("results/raw/wrk_*.txt"))]
os.makedirs("results", exist_ok=True)
with open(OUT_CSV, "w", newline="", encoding="utf-8") as target:
    writer = csv.DictWriter(target, fieldnames=FIELDS)
    writer.writeheader()
    writer.writerows(rows)
with open(OUT_MD, "w", encoding="utf-8") as target:
    target.write("| experimento | n | rep | rps | p99_ms | latencia_media_ms | non2xx | socket_errors | archivo |\n")
    target.write("|---|---:|---:|---:|---:|---:|---:|---:|---|\n")
    for row in rows:
        target.write("| " + " | ".join(str(row[key]) for key in FIELDS) + " |\n")
if not rows:
    print("PENDIENTE: no hay results/raw/wrk_*.txt; se escribieron tablas solo con cabecera.")
else:
    print(f"Escritas {len(rows)} filas desde salidas wrk existentes: {OUT_CSV} y {OUT_MD}")
