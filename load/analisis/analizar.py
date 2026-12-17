"""Analiza un perfil: series.csv (cada 15 s), resumen.json y gráficas.  Uso: analizar.py <carpeta>

Definiciones
  Capacidad         réplicas listas x 6 sol./s (objetivo del HPA por Pod).
  Tiempo de reacción desde que la carga supera la capacidad hasta que está lista la primera réplica nueva
                    ("primera") y hasta que están listas todas las que la carga máxima necesita ("completa").
  Rebote            una subida de réplicas posterior a una bajada, con la carga aún en marcha (oscilación).
  Arranque en frío  tiempo con mensajes en la cola y 0 réplicas listas del consumidor.
"""
import csv
import json
import math
import os
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

from datos import leer_k6, percentil, serie  # noqa: E402

OBJ, MAXIMO, SLO_MS = 6, 6, 400
SERV = ["pedidos", "orquestador", "facturacion", "rastreo", "notificaciones"]
COLOR = dict(zip(SERV, ["#0072B2", "#8A8A8A", "#D55E00", "#009E73", "#CC79A7"]))
D = sys.argv[1]
meta = json.load(open(D + "/meta.json"))
t0, fin_carga = meta["inicio"], meta["fin_carga"] - meta["inicio"]
total = meta["fin"] - t0

seg, dur, fallos, descartadas = leer_k6(D, meta["perfil"], t0)
rel = lambda s: {k: {t - t0: v for t, v in d.items()} for k, d in s.items()}          # noqa: E731
listas, pedidas = rel(serie(D, "replicas_listas", "deployment")), rel(serie(D, "replicas_pedidas", "deployment"))
colas = rel(serie(D, "colas", lambda m: m["queue"].removeprefix("q.")))
cpu = rel(serie(D, "cpu_pod", lambda m: (m["container"], m["pod"])))
sin_nodo = rel(serie(D, "pods_sin_nodo", lambda m: "x")).get("x", {})
cpu_total = rel(serie(D, "cpu_cluster", lambda m: "x")).get("x", {})
cpu_disp = rel(serie(D, "cpu_cluster_total", lambda m: "x")).get("x", {})


def ventana(t, ancho, campo):
    return [seg[x][campo] for x in range(t - ancho + 1, t + 1) if x in seg]


def en(d, t):
    """Último valor conocido en t."""
    ks = [k for k in d if k <= t]
    return d[max(ks)] if ks else 0


pasos = list(range(0, total + 1, 5))
L = {s: {t: en(listas.get(s, {}), t) for t in pasos} for s in SERV}
P = {s: {t: en(pedidas.get(s, {}), t) for t in pasos} for s in SERV}
# Una cola sin serie en Prometheus es "sin dato", no una cola vacía
CON_COLA = [s for s in SERV if colas.get(s)]
Q = {s: {t: en(colas[s], t) for t in pasos} for s in CON_COLA}
carga = {t: sum(ventana(t, 15, "n") + ventana(t, 15, "desc")) / 15 for t in pasos}

# --- reacción de la API
exceso = next((t for t in pasos if t >= 10 and carga[t] > L["pedidos"][t] * OBJ), None)
necesarias = min(MAXIMO, math.ceil(max(carga.values()) / OBJ))
primera = completa = None
if exceso is not None:
    base = L["pedidos"][exceso]
    primera = next((t - exceso for t in pasos if t > exceso and L["pedidos"][t] > base), None)
    completa = next((t - exceso for t in pasos if t > exceso and L["pedidos"][t] >= necesarias), None)

subida = next((t for t in pasos if t > 0 and L["pedidos"][t] > L["pedidos"][0]), None)      # primera réplica nueva


def rebotes(d):
    n, bajo, previo = 0, False, None
    for t in pasos:
        if t > fin_carga:
            break
        if previo is not None and d[t] < previo:
            bajo = True
        elif previo is not None and d[t] > previo and bajo:
            n, bajo = n + 1, False
        previo = d[t]
    return n


def frios(s):
    if s not in Q:
        return None
    out, desde = [], None
    for t in pasos:
        if Q[s][t] > 0 and L[s][t] == 0:
            desde = t if desde is None else desde
        elif desde is not None and L[s][t] > 0:
            out.append(t - desde); desde = None
        elif Q[s][t] == 0:
            desde = None
    return out


def buenas():
    return sum(1 for x in dur if x < SLO_MS) / len(dur)


cpu_pod = {s: [v for (c, _), d in cpu.items() if c == s for v in d.values()] for s in SERV + ["gateway", "postgres", "rabbitmq", "keycloak"]}
en_carga = [t for t in pasos if t <= fin_carga]
res = {
    "perfil": meta["perfil"], "configuracion": meta["configuracion"], "base": meta["base"],
    "solicitudes": len(dur), "descartadas_por_k6": int(descartadas), "carga_max_rps": round(max(carga.values()), 1),
    "p50_ms": round(percentil(dur, .5)), "p95_ms": round(percentil(dur, .95)), "p99_ms": round(percentil(dur, .99)),
    "tasa_error": fallos / len(dur), "bajo_400ms": buenas(),
    "cumple_slo": bool(percentil(dur, .95) < SLO_MS and fallos / len(dur) < .001),
    "replicas": {s: [int(min(L[s][t] for t in en_carga)), int(max(L[s].values()))] for s in SERV},
    "replicas_necesarias": necesarias, "primera_subida_s": subida, "carga_en_primera_subida": round(carga[subida], 1) if subida else None, "t_exceso_s": exceso, "reaccion_primera_s": primera, "reaccion_completa_s": completa,
    "rebotes": {s: rebotes(P[s]) for s in SERV},
    "arranques_en_frio_s": {s: frios(s) for s in ("facturacion", "notificaciones")},
    "cola_max": {s: int(max(Q[s].values())) if s in Q else None for s in SERV},
    "drenaje_tras_carga_s": next((t - fin_carga for t in pasos if t >= fin_carga and sum(Q[s][t] for s in CON_COLA) == 0), None),
    "pods_sin_nodo_max": int(max(sin_nodo.values(), default=0)),
    "cpu_max_pod": {s: round(max(v), 2) for s, v in cpu_pod.items() if v},
    "cpu_cluster_max": round(max(cpu_total.values(), default=0), 2), "cpu_cluster_disponible": max(cpu_disp.values(), default=0),
}
json.dump(res, open(D + "/resumen.json", "w"), indent=1, ensure_ascii=False)

# --- serie cada 15 s
with open(D + "/series.csv", "w", newline="", encoding="utf-8") as f:
    w = csv.writer(f)
    w.writerow(["t_s", "carga_rps", "p95_ms", "error_pct"] + [f"replicas_{s}" for s in SERV] + [f"cola_{s}" for s in SERV]
               + [f"cpu_max_{s}" for s in SERV] + ["pods_sin_nodo"])
    filas = []
    for t in range(15, total + 1, 15):
        d = [x for v in ventana(t, 15, "dur") for x in v]
        n = len(d)
        tp = t - t % 5
        c = [max([en(v, t) for (k, _), v in cpu.items() if k == s and any(t - 15 < x <= t for x in v)], default=0) for s in SERV]
        fila = [t, round(carga[tp], 1), round(percentil(d, .95)) if n else "", round(100 * sum(ventana(t, 15, "err")) / n, 2) if n else ""]
        fila += [int(L[s][tp]) for s in SERV] + [int(Q[s][tp]) if s in Q else "" for s in SERV] + [round(x, 3) for x in c] + [int(en(sin_nodo, t))]
        filas.append(fila); w.writerow(fila)

# --- gráficas
plt.rcParams.update({"font.size": 8.5, "axes.spines.top": False, "axes.spines.right": False, "axes.grid": True,
                     "grid.color": "#E3E3E3", "axes.axisbelow": True, "axes.titlesize": 9.5, "axes.titleweight": "bold",
                     "axes.titlelocation": "left", "legend.frameon": False})
fig, ax = plt.subplots(5, 1, figsize=(7.2, 8.6), sharex=True, height_ratios=[1, 1.3, 1, .8, 1.2])
m = lambda t: t / 60                                                                    # noqa: E731
x = [m(t) for t in pasos]
ax[0].fill_between(x, list(carga.values()), color="#0072B2", alpha=.25, lw=0); ax[0].plot(x, list(carga.values()), color="#0072B2", lw=1.3)
ax[0].set_title("Carga ofrecida (solicitudes/s)")
for s in SERV:
    desfase = .07 * (SERV.index(s) - 2)                       # evita que una línea tape a otra del mismo valor
    ax[1].step(x, [v + desfase for v in L[s].values()], where="post", color=COLOR[s], lw=2 if s == "pedidos" else 1.3, label=s)
ax[1].set_title("Réplicas listas"); ax[1].legend(ncols=5, loc="upper center", bbox_to_anchor=(.5, 1.02), fontsize=7.5)
ax[1].set_ylim(-.3, 8); ax[1].set_yticks(range(0, 8, 2))
f4 = [f for f in filas if f[2] != ""]
ax[2].plot([m(f[0]) for f in f4], [f[2] for f in f4], color="#0072B2", lw=1.3)
ax[2].axhline(SLO_MS, color="#B00020", lw=1, ls="--"); ax[2].annotate("SLO 400 ms", (x[-1], SLO_MS), color="#B00020", ha="right", va="bottom", fontsize=7.5)
ax[2].set_title("Latencia p95 vista por el cliente (ms, ventanas de 15 s)")
if max(f[2] for f in f4) > 4000:
    ax[2].set_yscale("log")
else:
    ax[2].set_ylim(0)
ax[3].plot([m(f[0]) for f in f4], [f[3] for f in f4], color="#B00020", lw=1.3); ax[3].set_title("Tasa de error (%)")
ax[3].set_ylim(0, max(1, 1.1 * max(f[3] for f in f4)))
for s in CON_COLA:
    ax[4].plot(x, list(Q[s].values()), color=COLOR[s], lw=1.3)
ax[4].set_title("Mensajes en cola (listos + sin confirmar)" + ("" if len(CON_COLA) == len(SERV) else " · sin dato: " + ", ".join(s for s in SERV if s not in Q))); ax[4].set_ylim(0); ax[4].set_xlabel("minutos")
for a in ax:
    a.axvline(m(fin_carga), color="#777", lw=.8, ls=":")
ax[0].annotate("fin de la carga", (m(fin_carga), ax[0].get_ylim()[1]), fontsize=7.5, color="#555", ha="right", va="top", xytext=(-3, 0), textcoords="offset points")
fig.tight_layout(); fig.savefig(D + "/grafica.png", dpi=170); plt.close(fig)

fig, ax = plt.subplots(figsize=(7.2, 2.6))
for s in SERV + ["gateway", "postgres"]:
    y = [max([en(v, t) for (k, _), v in cpu.items() if k == s and any(t - 15 < z <= t for z in v)], default=0) for t in pasos]
    ax.plot(x, y, lw=1.3, label=s, color=COLOR.get(s, {"gateway": "#E69F00", "postgres": "#333333"}.get(s)))
ax.set_title("CPU del Pod más cargado de cada servicio (núcleos)"); ax.set_xlabel("minutos"); ax.set_ylim(0)
ax.legend(ncols=1, fontsize=7.5, loc="center left", bbox_to_anchor=(1, .5))
fig.tight_layout(); fig.savefig(D + "/cpu.png", dpi=170)
print(json.dumps(res, indent=1, ensure_ascii=False))
assert os.path.getsize(D + "/grafica.png")
