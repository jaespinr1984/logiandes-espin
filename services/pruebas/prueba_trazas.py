"""Comprueba, sin RabbitMQ ni PostgreSQL, que una solicitud y su mensaje quedan en la MISMA traza.
Uso: docker run --rm logiandes/servicios:pf2 python -m pruebas.prueba_trazas"""
import contextlib
import io
import json
import logging
import os
import types

os.environ["SERVICIO"] = "facturacion"
from flask import Flask  # noqa: E402
from opentelemetry import trace  # noqa: E402
from opentelemetry.exporter.otlp.proto.http.trace_exporter import OTLPSpanExporter  # noqa: E402,F401
from opentelemetry.sdk.trace import TracerProvider  # noqa: E402
from opentelemetry.sdk.trace.export import SimpleSpanProcessor  # noqa: E402
from opentelemetry.sdk.trace.export.in_memory_span_exporter import InMemorySpanExporter  # noqa: E402

from borde import exportador  # noqa: E402
from comun import bd, mensajeria, metricas, registro, trazas  # noqa: E402

memoria = InMemorySpanExporter()
proveedor = TracerProvider()
proveedor.add_span_processor(SimpleSpanProcessor(memoria))
trace.set_tracer_provider(proveedor)
registro.configurar()
texto = io.StringIO()
logging.getLogger().handlers[0].stream = texto

# 1. Solicitud HTTP: abre la traza, la devuelve en X-Trace-Id y la deja lista para el outbox
app = Flask(__name__)
metricas.instrumentar_flask(app)
trazas.instrumentar_flask(app)
guardado = {}


@app.post("/api/pedidos")
def crear():
    guardado["traza"] = trazas.traceparent()
    return "", 201


r = app.test_client().post("/api/pedidos", headers={"X-Request-ID": "r1"})
tid = r.headers["X-Trace-Id"]
assert r.status_code == 201 and tid in guardado["traza"]
app.test_client().get("/salud")
assert not trace.get_current_span().get_span_context().is_valid, "la traza quedó abierta"


# 2. Relevo: publica con la cabecera traceparent
class Cursor:
    rowcount = 1

    def execute(self, *_):
        pass

    def fetchall(self):
        return [(1, "m1", "ex", "rk", "ReservarCredito", {"correlation_id": "p1"}, guardado["traza"]),
                (2, "m2", "ex", "rk", "ReservarCredito", {"correlation_id": "p2"}, None)]


@contextlib.contextmanager
def transaccion(*_):
    yield Cursor()


bd.transaccion = transaccion
enviados, acks = [], []
canal = types.SimpleNamespace(basic_publish=lambda **k: enviados.append(k), basic_ack=acks.append,
                              basic_reject=lambda *a, **k: acks.append("rechazo"))
assert mensajeria._publicar_lote(canal) == 2
props = enviados[0]["properties"]
assert tid in props.headers["traceparent"] and "traceparent" not in enviados[1]["properties"].headers

# 3. Consumidor: continúa la misma traza; un fallo transitorio la marca con error y conserva la cabecera al reintentar
vista = {}
mensajeria._procesar(canal, canal, types.SimpleNamespace(delivery_tag=7), props, b'{"tipo":"ReservarCredito"}', "facturacion",
                     {"ReservarCredito": lambda cur, m: vista.update(t=trazas.traceparent())})
assert tid in vista["t"] and acks == [7]


def falla(cur, m):
    raise RuntimeError("simulado")


mensajeria._procesar(canal, canal, types.SimpleNamespace(delivery_tag=8), props, b'{"tipo":"ReservarCredito"}', "facturacion",
                     {"ReservarCredito": falla})
assert tid in enviados[-1]["properties"].headers["traceparent"]

tramos = [s for s in memoria.get_finished_spans() if f"{s.context.trace_id:032x}" == tid]
assert {s.name for s in tramos} == {"POST /api/pedidos", "publicar ReservarCredito", "procesar ReservarCredito"}, tramos
lineas = [json.loads(x) for x in texto.getvalue().splitlines()]
assert any(x.get("trace_id") == tid and "procesado" in x["mensaje"] for x in lineas)

# 4. Exportador del borde
L = '<190>Dec 17 10:00:00 gw borde: {"sitio":"api","metodo":"POST","estado":"%s","upstream":"%s","duracion":"0.050"}'
for e, u in (("201", "201"), ("403", ""), ("429", ""), ("502", "502, 502"), ("403", "403")):
    exportador.registrar(L % (e, u))
v = exportador.SOLICITUDES
assert v.labels("api", "POST", "403", "waf")._value.get() == 1 and v.labels("api", "POST", "403", "servicio")._value.get() == 1
assert v.labels("api", "POST", "429", "limite")._value.get() == 1 and v.labels("api", "POST", "502", "servicio")._value.get() == 1
print("OK: HTTP -> outbox -> RabbitMQ -> consumidor en una sola traza; registros y métricas del borde correctos")
