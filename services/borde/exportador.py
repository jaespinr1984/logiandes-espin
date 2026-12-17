"""Métricas del borde a partir del registro de Nginx (proyecto final).

Va junto a Nginx en el mismo Pod. Nginx le envía cada línea de acceso por UDP local (syslog) y este proceso la
convierte en métricas. Se mide en el borde porque es lo que ve el cliente: incluye los 502 cuando el servicio cae,
que las métricas del propio servicio no pueden contar.

  origen = servicio  respondió la API o Keycloak
           waf       403 de ModSecurity (la solicitud no llegó al servicio)
           limite    429 por limitación de tasa
           borde     otra respuesta de Nginx (404, 502 sin servicio...)
"""
import json
import os
import socket

from prometheus_client import Counter, Histogram, start_http_server

SOLICITUDES = Counter("borde_solicitudes_total", "Solicitudes atendidas en el borde", ["sitio", "metodo", "estado", "origen"])
DURACION = Histogram("borde_duracion_segundos", "Duración vista en el borde (solo las que llegaron al servicio)", ["sitio"],
                     buckets=(.01, .025, .05, .1, .2, .3, .4, .6, 1, 2, 5, 10))
METODOS = {"GET", "HEAD", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"}


def origen(estado, upstream):
    if upstream not in ("", "-"):
        return "servicio"
    return {"403": "waf", "429": "limite"}.get(estado, "borde")


def registrar(linea):
    d = json.loads(linea[linea.index("{"):])
    estado, o = d["estado"], origen(d["estado"], d["upstream"])
    metodo = d["metodo"] if d["metodo"] in METODOS else "otro"
    SOLICITUDES.labels(d["sitio"], metodo, estado, o).inc()
    if o == "servicio":
        DURACION.labels(d["sitio"]).observe(float(d["duracion"]))


def main():
    for sitio in ("api", "auth"):                      # las series existen desde el arranque, en 0
        DURACION.labels(sitio)
        SOLICITUDES.labels(sitio, "POST", "403", "waf")
        SOLICITUDES.labels(sitio, "POST", "429", "limite")
    for estado, o in (("201", "servicio"), ("502", "servicio"), ("503", "servicio"), ("504", "servicio")):
        SOLICITUDES.labels("api", "POST", estado, o)
    start_http_server(int(os.environ.get("PUERTO_METRICAS", "9113")))
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 1 << 20)
    s.bind(("127.0.0.1", int(os.environ.get("PUERTO_SYSLOG", "5514"))))
    print("Exportador del borde listo", flush=True)
    while True:
        try:
            registrar(s.recv(8192).decode("utf-8", "replace"))
        except (ValueError, KeyError) as e:
            print(f"línea ignorada: {e}", flush=True)


if __name__ == "__main__":
    main()
