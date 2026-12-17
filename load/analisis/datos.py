"""Lectura de los datos crudos: JSON de Prometheus y CSV de k6."""
import csv
import gzip
import json
import math
import os


def serie(carpeta, nombre, etiqueta):
    """{valor de etiqueta: {t: v}}. 'etiqueta' puede ser una función que recibe las etiquetas."""
    ruta = os.path.join(carpeta, "crudo", nombre + ".json")
    if not os.path.exists(ruta) or not os.path.getsize(ruta):
        return {}
    clave = etiqueta if callable(etiqueta) else (lambda m: m.get(etiqueta, ""))
    out = {}
    for r in json.load(open(ruta, encoding="utf-8"))["data"]["result"]:
        d = out.setdefault(clave(r["metric"]), {})
        for t, v in r["values"]:
            v = float(v)
            if not math.isnan(v):
                d[int(t)] = max(v, d.get(int(t), v))
    return out


def percentil(valores, p):
    v = sorted(valores)
    if not v:
        return float("nan")
    k = (len(v) - 1) * p
    i = int(k)
    return v[i] + (v[min(i + 1, len(v) - 1)] - v[i]) * (k - i)


def leer_k6(carpeta, perfil, inicio):
    """(por_segundo, duraciones, fallos, descartadas): tiempos relativos al inicio de la prueba."""
    seg, duraciones, fallos, n, descartadas = {}, [], 0, 0, 0
    with gzip.open(os.path.join(carpeta, "k6.csv.gz"), "rt", encoding="utf-8", newline="") as f:
        for fila in csv.DictReader(f):
            m = fila["metric_name"]
            if m not in ("http_req_duration", "http_req_failed", "dropped_iterations"):
                continue
            if fila.get("scenario") != perfil:                 # ignora la petición del token
                continue
            t, v = int(float(fila["timestamp"])) - inicio, float(fila["metric_value"])
            s = seg.setdefault(t, {"dur": [], "n": 0, "err": 0, "desc": 0})
            if m == "http_req_duration":
                s["dur"].append(v); s["n"] += 1; n += 1; duraciones.append(v)
            elif m == "http_req_failed":
                s["err"] += v; fallos += v
            else:
                s["desc"] += v; descartadas += v
    return seg, duraciones, fallos, descartadas
