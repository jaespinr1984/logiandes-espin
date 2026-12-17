"""Tabla 1 de la tarea (load/resultados/tabla-resultados.md) con los perfiles ya ejecutados."""
import json
import os

R = "load/resultados"
PERFILES = [("rampa", "inicial", "Rampa"), ("pico", "inicial", "Pico"), ("sostenida", "inicial", "Sostenida"),
            ("pico", "ajustada", "Pico (tras ajuste)")]
seg = lambda v: "no alcanzada" if v is None else f"{v} s"                               # noqa: E731
out = ["| Perfil | Réplicas mín./máx. de la API (facturación) | Tiempo de reacción (1.ª / completa) | p95 (ms) | Tasa de error | Rebotes API / facturación / notificaciones | Cumple SLO |",
       "|---|---|---|---|---|---|---|"]
for p, c, n in PERFILES:
    f = f"{R}/{p}-{c}/resumen.json"
    if not os.path.exists(f):
        out.append(f"| {n} | pendiente | | | | | |"); continue
    r = json.load(open(f)); a, b, o = r["replicas"]["pedidos"], r["replicas"]["facturacion"], r["rebotes"]
    antes = r["primera_subida_s"] and (r["t_exceso_s"] is None or r["primera_subida_s"] < r["t_exceso_s"])
    t = (f"sin retraso: 3.ª réplica a los {r['primera_subida_s']} s, con {r['carga_en_primera_subida']} sol./s" if antes else f"{seg(r['reaccion_primera_s'])} / {seg(r['reaccion_completa_s'])}")
    out.append(f"| {n} | {a[0]}/{a[1]} ({b[0]}/{b[1]}) | {t} | {r['p95_ms']} | {100 * r['tasa_error']:.3f} % | "
               f"{o['pedidos']} / {o['facturacion']} / {o['notificaciones']} | {'sí' if r['cumple_slo'] else 'no'} |")
open(f"{R}/tabla-resultados.md", "w", encoding="utf-8").write("\n".join(out) + "\n")
print("\n".join(out))
