"""Registros en JSON, una línea por evento, con el trace_id de la operación en curso (Loki <-> Tempo)."""
import datetime
import json
import logging
import sys

from . import config, trazas


class FormatoJson(logging.Formatter):
    def format(self, r):
        traza, tramo = trazas.ids()
        d = {"ts": datetime.datetime.fromtimestamp(r.created, datetime.timezone.utc).isoformat(timespec="milliseconds"),
             "nivel": r.levelname, "servicio": config.SERVICIO, "origen": r.name, "mensaje": r.getMessage()}
        if traza:
            d["trace_id"], d["span_id"] = traza, tramo
        if r.exc_info:
            d["excepcion"] = self.formatException(r.exc_info)
        return json.dumps(d, ensure_ascii=False)


def configurar():
    salida = logging.StreamHandler(sys.stdout)
    salida.setFormatter(FormatoJson())
    logging.basicConfig(level=logging.INFO, handlers=[salida], force=True)
    for ruidoso in ("pika", "werkzeug"):
        logging.getLogger(ruidoso).setLevel(logging.WARNING)
