"""Receptor de avisos de Alertmanager: hace de buscapersonas (page) y de sistema de tickets en el laboratorio.
Cada aviso queda en el registro del Pod:  kubectl -n monitoreo logs deploy/guardia -f"""
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

CANALES = {"/guardia": "GUARDIA", "/ticket": "TICKET"}


def describir(canal, aviso):
    estado = "DISPARADA" if aviso["status"] == "firing" else "RESUELTA"
    return (f"[{canal}] {estado} {aviso['labels'].get('alertname')} · {aviso['annotations'].get('summary', '')}"
            f" · inicio {aviso.get('startsAt', '')[:19]} · guía {aviso['annotations'].get('runbook_url', '-')}")


class Manejador(BaseHTTPRequestHandler):
    def do_GET(self):  # noqa: N802  (sonda)
        self.send_response(200)
        self.end_headers()

    def do_POST(self):  # noqa: N802
        cuerpo = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
        for aviso in cuerpo.get("alerts", []):
            print(describir(CANALES.get(self.path, self.path), aviso), flush=True)
        self.send_response(200)
        self.end_headers()

    def log_message(self, *_):
        pass


if __name__ == "__main__":
    print("Receptor de avisos listo", flush=True)
    ThreadingHTTPServer(("0.0.0.0", 8088), Manejador).serve_forever()
