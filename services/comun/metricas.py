"""Métricas Prometheus (Tarea 7), en un puerto aparte (9090) para no mezclarlas con la API.

  http_server_request_duration_seconds   histograma por método, ruta y código (nombre de OpenTelemetry).
                                         Prometheus Adapter deriva de su _count las solicitudes/s por Pod.
  logiandes_bd_transaccion_segundos      duración de las transacciones (presupuesto de latencia de los datos).
  logiandes_mensajes_total               mensajes tratados por los consumidores, según el resultado.
"""
import datetime
import os
import time

from prometheus_client import Counter, Histogram, start_http_server

DURACION = Histogram(
    "http_server_request_duration_seconds", "Duración de las solicitudes HTTP de la API",
    ["http_request_method", "http_route", "http_response_status_code"],
    buckets=(.01, .025, .05, .1, .2, .3, .4, .6, 1, 2, 5, 10),      # 0,4 s = umbral del SLO
)
BD = Histogram(
    "logiandes_bd_transaccion_segundos", "Duración de las transacciones en PostgreSQL, COMMIT síncrono incluido",
    ["operacion"], buckets=(.002, .005, .01, .025, .05, .1, .2, .4, 1, 5),
)
MENSAJES = Counter("logiandes_mensajes_total", "Mensajes tratados por el consumidor", ["resultado"])


RECHAZADAS = Counter("logiandes_solicitudes_rechazadas_total", "Solicitudes rechazadas con 503 por saturación")
EDAD = Histogram(
    "logiandes_mensaje_edad_segundos", "Tiempo desde que ocurrió el evento hasta que quedó tratado",
    buckets=(.1, .25, .5, 1, 2, 5, 10, 30, 60, 300, 900),
)


def observar_edad(ocurrido_en):
    if ocurrido_en:
        t = datetime.datetime.fromisoformat(ocurrido_en)
        EDAD.observe(max(0.0, (datetime.datetime.now(datetime.timezone.utc) - t).total_seconds()))


def iniciar_metricas():
    start_http_server(int(os.environ.get("PUERTO_METRICAS", "9090")))


def instrumentar_flask(app):
    from flask import g, request
    # La serie existe desde el arranque (en 0): un Pod nuevo no aparece "sin métrica" ante el HPA.
    DURACION.labels("POST", "/api/pedidos", "201")

    @app.before_request
    def _inicio():
        g.t0 = time.perf_counter()

    @app.after_request
    def _fin(respuesta):
        # Las sondas no son demanda de clientes: no deben provocar escalado.
        if not request.path.startswith("/salud") and "t0" in g:
            ruta = request.url_rule.rule if request.url_rule else "desconocida"
            DURACION.labels(request.method, ruta, str(respuesta.status_code)).observe(time.perf_counter() - g.t0)
        return respuesta
