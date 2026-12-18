"""Impacto y recuperación de un experimento, vistos por el cliente (k6).   Uso: analizar.py <carpeta>
RTO = del fallo hasta el inicio de la primera ventana de 15 s seguidos sin ningún error, después del último tramo con errores."""
import collections
import csv
import json
import os
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

D = sys.argv[1]
hitos = {k: int(v) for k, v in (x.strip().split(";") for x in open(D + "/hitos.csv") if x.strip())}
t0, fallo = hitos["inicio"], hitos["fallo"]
total, malas, dur = collections.Counter(), collections.Counter(), collections.defaultdict(list)
for f in csv.DictReader(open(D + "/k6.csv")):
    t = int(f["timestamp"])
    if f["metric_name"] == "http_req_failed":
        total[t] += 1
        malas[t] += float(f["metric_value"]) > 0
    elif f["metric_name"] == "http_req_duration":
        dur[t].append(float(f["metric_value"]))
fin = max(total)


def p95(a, b):
    v = sorted(x for t in range(a, b) for x in dur[t])
    return round(v[int(.95 * (len(v) - 1))]) if v else None


con_error = [t for t in range(fallo, fin + 1) if malas[t]]
recuperado = fallo
if con_error:
    recuperado = next((t + 1 for t in con_error if not any(malas[x] for x in range(t + 1, t + 16)) and t + 15 <= fin), None)
r = {
    "solicitudes": sum(total.values()), "con_error": sum(malas.values()),
    "errores_antes_del_fallo": sum(malas[t] for t in range(t0, fallo)),
    "rto_segundos": None if recuperado is None else recuperado - fallo,
    "p95_antes_ms": p95(t0 + 20, fallo), "p95_primer_minuto_ms": p95(fallo, fallo + 60),
    "p95_final_ms": p95(max(fin - 45, fallo), fin + 1),
}
r["tasa_de_error"] = round(r["con_error"] / max(1, r["solicitudes"]), 4)
for linea in open(D + "/comprobacion.csv"):
    if ";" in linea:
        k, v = linea.strip().split(";")
        r[k] = int(v)


def serie(nombre, filtro=lambda m: True):
    ruta = f"{D}/crudo/{nombre}.json"
    d = collections.defaultdict(float)
    if os.path.exists(ruta):
        try:
            for s in json.load(open(ruta))["data"]["result"]:
                if filtro(s["metric"]):
                    for t, v in s["values"]:
                        if v != "NaN":
                            d[int(t) - t0] += float(v)
        except (ValueError, KeyError):
            pass
    return sorted(d.items())


primarios = serie("bd_primarios")
if primarios:
    r["primarios_min"], r["primarios_max"] = int(min(v for _, v in primarios)), int(max(v for _, v in primarios))
cola = serie("colas", lambda m: m.get("queue") == "q.facturacion")
if cola:
    r["cola_facturacion_max"] = int(max(v for _, v in cola))
json.dump(r, open(D + "/resultado.json", "w"), indent=1, ensure_ascii=False)
for k, v in r.items():
    print(f"{k:34}{v}")

fig, ejes = plt.subplots(3, 1, figsize=(10, 8), sharex=True)
xs = range(0, fin - t0 + 1)
ejes[0].bar(xs, [total[t0 + x] - malas[t0 + x] for x in xs], width=1, color="#2a7f9e", label="correctas/s")
ejes[0].bar(xs, [malas[t0 + x] for x in xs], width=1, bottom=[total[t0 + x] - malas[t0 + x] for x in xs], color="#c0392b", label="con error/s")
ejes[0].set_ylabel("solicitudes/s")
ejes[1].plot(list(range(0, fin - t0, 5)), [p95(t0 + x, t0 + x + 5) or 0 for x in range(0, fin - t0, 5)], color="#7d3c98", label="p95 (cada 5 s)")
ejes[1].axhline(400, color="gray", ls=":", label="objetivo 400 ms")
ejes[1].set_ylabel("ms")
for cola_, c in (("q.facturacion", "#d35400"), ("q.orquestador", "#2e86c1")):
    s = serie("colas", lambda m, q=cola_: m.get("queue") == q)
    if s:
        ejes[2].plot(*zip(*s), color=c, label=cola_)
for dep, c in (("pedidos", "#1e8449"), ("facturacion", "#b7950b")):
    s = serie("replicas_listas", lambda m, n=dep: m.get("deployment") == n)
    if s:
        ejes[2].plot(*zip(*s), color=c, ls="--", label=f"réplicas {dep}")
ejes[2].set_ylabel("mensajes / réplicas")
ejes[2].set_xlabel("segundos desde el inicio de la carga")
for e in ejes:
    e.axvline(fallo - t0, color="red", lw=1)
    if "restaurado" in hitos:
        e.axvline(hitos["restaurado"] - t0, color="green", lw=1)
    e.grid(alpha=.3)
    e.legend(loc="upper right", fontsize=8)
ejes[0].set_title(f"{os.path.basename(D)}: rojo = fallo, verde = fin del fallo · RTO {r['rto_segundos']} s · perdidos {r.get('perdidos', '?')}")
plt.tight_layout()
plt.savefig(D + "/grafica.png", dpi=120)
