import argparse
import csv
import json
import statistics

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import psycopg

p = argparse.ArgumentParser(description="Calcula RTO, RPO y latencia p95 de un experimento de conmutacion")
p.add_argument("--modo", required=True)
p.add_argument("--csv", required=True)
p.add_argument("--ack", required=True)
p.add_argument("--caida", required=True, help="archivo con el epoch de la caida")
a = p.parse_args()

filas = list(csv.DictReader(open(a.csv)))
t_caida = float(open(a.caida).read().strip())
ultimo_ack = int(open(a.ack).read().strip())

oks = [r for r in filas if r["resultado"] == "ok"]
t0 = float(filas[0]["epoch"])
antes = [float(r["latencia_ms"]) for r in oks if float(r["epoch"]) < t_caida]
errores_tras_caida = [float(r["epoch"]) for r in filas if r["resultado"] == "error" and float(r["epoch"]) >= t_caida]
desde = errores_tras_caida[0] if errores_tras_caida else t_caida
despues = [r for r in oks if float(r["epoch"]) > desde]
primera = float(despues[0]["epoch"]) if despues else None
rto = round(primera - t_caida, 1) if primera else None
p95 = round(statistics.quantiles(antes, n=100)[94], 2) if len(antes) > 20 else None
p50 = round(statistics.median(antes), 2) if antes else None
errores = sum(1 for r in filas if r["resultado"] == "error")
duplicados = sum(1 for r in filas if r["resultado"] == "duplicado")

with psycopg.connect(port=5000, connect_timeout=5) as conn:
    presentes = conn.execute("SELECT count(*) FROM prueba_failover WHERE id <= %s", (ultimo_ack,)).fetchone()[0]
    faltan = [x[0] for x in conn.execute(
        "SELECT g FROM generate_series(1, %s) g WHERE NOT EXISTS (SELECT 1 FROM prueba_failover WHERE id = g) ORDER BY g",
        (ultimo_ack,)).fetchall()]
    nuevo_primario = conn.execute("SELECT inet_server_addr()::text").fetchone()[0]
    sync = conn.execute("SHOW synchronous_standby_names").fetchone()[0]

confirmados = [int(r["id"]) for r in oks]
perdidos = [i for i in faltan if i in set(confirmados)]

res = {
    "modo": a.modo,
    "synchronous_standby_names": sync,
    "ultimo_ack": ultimo_ack,
    "presentes_en_nuevo_primario": presentes,
    "escrituras_confirmadas_perdidas": len(perdidos),
    "ids_perdidos": perdidos[:50],
    "rto_segundos": rto,
    "latencia_p50_ms": p50,
    "latencia_p95_ms": p95,
    "intentos_fallidos_durante_caida": errores,
    "reintentos_duplicados": duplicados,
    "nuevo_primario": nuevo_primario,
}
print(json.dumps(res, indent=2, ensure_ascii=False))
json.dump(res, open(f"/evidencias/resultado-{a.modo}.json", "w"), indent=2, ensure_ascii=False)

segundos = {}
for r in oks:
    s = int(float(r["epoch"]) - t0)
    segundos[s] = segundos.get(s, 0) + 1
xs = list(range(0, int(float(filas[-1]["epoch"]) - t0) + 1))
ys = [segundos.get(x, 0) for x in xs]
plt.figure(figsize=(9, 4))
plt.plot(xs, ys, color="#1f6f8b", label="escrituras confirmadas/s")
plt.axvline(t_caida - t0, color="red", linestyle="--", label="kill -9 al primario")
if primera:
    plt.axvline(primera - t0, color="green", linestyle="--", label="nuevo primario acepta escrituras")
plt.title(f"Conmutacion por error ({a.modo}): RTO {rto} s, escrituras perdidas {len(perdidos)}, p95 {p95} ms")
plt.xlabel("Tiempo (s)")
plt.ylabel("Escrituras/s")
plt.grid(alpha=0.3)
plt.legend(loc="lower right")
plt.tight_layout()
plt.savefig(f"/evidencias/grafica-{a.modo}.png", dpi=120)
print(f"Grafica guardada en evidencias/grafica-{a.modo}.png")
