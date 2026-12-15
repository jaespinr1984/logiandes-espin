"""Pequeño servidor HTTP de salud (/salud) para los consumidores.

En Kubernetes lo usan las sondas (readiness/liveness) y, en la Tarea 6, sirve para
demostrar las políticas de autorización de la malla: solo las identidades permitidas
pueden llamarlo (por ejemplo, pedidos -> facturación sí; notificaciones -> facturación no).
"""
import json
import os
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from . import config


class _Manejador(BaseHTTPRequestHandler):
    def do_GET(self):  # noqa: N802
        if self.path.startswith("/salud"):
            cuerpo = json.dumps({"servicio": config.SERVICIO, "estado": "ok"}).encode()
            self.send_response(200)
        else:
            cuerpo = b'{"error":"no existe"}'
            self.send_response(404)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(cuerpo)))
        self.end_headers()
        self.wfile.write(cuerpo)

    def log_message(self, *args):  # silencia el log de cada sonda
        pass


def iniciar_salud():
    puerto = int(os.environ.get("PUERTO_SALUD", "8081"))
    servidor = ThreadingHTTPServer(("0.0.0.0", puerto), _Manejador)
    threading.Thread(target=servidor.serve_forever, name="salud", daemon=True).start()
