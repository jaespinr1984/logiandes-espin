"""Quién usa el procesador dentro de la máquina de Docker: compara /proc durante N segundos (contenedor con --pid host)."""
import collections
import os
import sys
import time

N = int(sys.argv[1]) if len(sys.argv) > 1 else 20
HZ = os.sysconf("SC_CLK_TCK")


def foto():
    r = {}
    for p in os.listdir("/proc"):
        if p.isdigit():
            try:
                t = open(f"/proc/{p}/stat").read()
                orden = open(f"/proc/{p}/cmdline", "rb").read().replace(b"\0", b" ").decode("utf-8", "replace")[:60]
            except OSError:
                continue
            n, c = t[t.index("(") + 1:t.rindex(")")], t[t.rindex(")") + 2:].split()
            r[p, c[19]] = (n, orden, int(c[11]), int(c[12]), int(c[13]) + int(c[14]), int(c[21]) * 4096)
    return r


def cpu():
    return [int(x) for x in open("/proc/stat").readline().split()[1:9]], int([x for x in open("/proc/stat") if x.startswith("processes")][0].split()[1]), \
        int([x for x in open("/proc/stat") if x.startswith("ctxt")][0].split()[1])


a, (ca, pa, xa) = foto(), cpu()
time.sleep(N)
b, (cb, pb, xb) = foto(), cpu()
d = [y - x for x, y in zip(ca, cb)]
print("CPU de la máquina: " + "  ".join(f"{n}={100 * v / sum(d):.0f}%" for n, v in zip(("usuario", "nice", "sistema", "libre", "espera_disco", "irq", "softirq", "robado"), d)))
print(f"procesos nuevos/s={(pb - pa) / N:.1f}  cambios de contexto/s={(xb - xa) / N:.0f}")
u, s, h, m, k = (collections.Counter() for _ in range(5))
for clave, (n, orden, us, sy, hi, rss) in b.items():
    x = a.get(clave, (n, orden, 0, 0, 0, 0))
    g = n if n not in ("python", "java", "beam.smp") else f"{n} {orden[-28:]}"
    g = g.split("/")[0] if g.startswith(("kworker", "ksoftirqd")) else g
    u[g] += us - x[2]; s[g] += sy - x[3]; h[g] += max(0, hi - x[4]); m[g] += rss; k[g] += 1
print(f"{'proceso':46}{'nº':>5}{'usuario':>9}{'sistema':>9}{'hijos':>8}{'MB':>7}   (núcleos)")
for g, _ in sorted(((g, u[g] + s[g] + h[g]) for g in k), key=lambda t: -t[1])[:28]:
    print(f"{g[:45]:46}{k[g]:5}{u[g] / HZ / N:9.2f}{s[g] / HZ / N:9.2f}{h[g] / HZ / N:8.2f}{m[g] / 1e6:7.0f}")
print(f"suma de procesos: usuario {sum(u.values()) / HZ / N:.2f}  sistema {sum(s.values()) / HZ / N:.2f}")
