"""Calcula requests a partir del consumo con carga moderada y los escribe en k8s/base/30-servicios.yaml.

  CPU de pedidos      = p95 por Pod / 0,60  -> con la carga media el Pod queda en el objetivo del HPA (60 %)
                        y cualquier exceso sobre la media inicia el escalado.
  CPU de consumidores = p95 por Pod x 1,2   (escalan por cola, no por CPU: basta un margen)
  Memoria             = máximo x 1,2, en múltiplos de 16 MiB
"""
import csv
import math
import re

from datos import percentil, serie

D = "load/resultados/dimensionamiento"
YAML = "k8s/base/30-servicios.yaml"
TOPE = {"pedidos": 1000}                                         # milinúcleos; iguales al limit
par = lambda m: (m.get("container"), m.get("pod"))               # noqa: E731
cpu, mem = serie(D, "cpu_pod", par), serie(D, "memoria_pod", par)
texto = open(YAML, encoding="utf-8").read()
filas = []
for s in ("pedidos", "orquestador", "facturacion", "rastreo", "notificaciones"):
    c = [v * 1000 for (cont, _), d in cpu.items() if cont == s for v in d.values()]
    m = [v / 2**20 for (cont, _), d in mem.items() if cont == s for v in d.values()]
    if not c or not m:
        raise SystemExit(f"Sin datos de consumo de {s}: ¿Prometheus lee cAdvisor? No se cambió el YAML.")
    p50, p95, mx = percentil(c, .5), percentil(c, .95), max(m)
    rc = max(20, math.ceil((p95 / .60 if s == "pedidos" else p95 * 1.2) / 10) * 10)
    rc = min(rc, TOPE.get(s, 500))
    rm = min(256, max(48, math.ceil(mx * 1.2 / 16) * 16))
    texto, n = re.subn(r"requests: \{cpu: (\w+), memory: (\w+)\}  # dimensionado:" + s + r"\b",
                       f"requests: {{cpu: {rc}m, memory: {rm}Mi}}  # dimensionado:{s}", texto)
    assert n == 1, s
    filas.append([s, round(p50), round(p95), round(max(c)), round(mx), rc, rm])
open(YAML, "w", encoding="utf-8", newline="\n").write(texto)
cab = ["servicio", "cpu_p50_m", "cpu_p95_m", "cpu_max_m", "memoria_max_MiB", "request_cpu_m", "request_memoria_MiB"]
with open(D + "/consumo.csv", "w", newline="", encoding="utf-8") as f:
    csv.writer(f).writerows([cab] + filas)
print("".join(f"{x:>21}" for x in cab))
for f in filas:
    print("".join(f"{x:>21}" for x in f))
