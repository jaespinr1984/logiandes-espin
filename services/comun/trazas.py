"""Trazas distribuidas con OpenTelemetry (proyecto final).

El contexto W3C (traceparent) viaja: solicitud HTTP -> fila del outbox -> cabecera del mensaje de RabbitMQ ->
consumidor -> su outbox -> ... así un pedido completo (5 servicios) es UNA sola traza.
Sin OTEL_EXPORTER_OTLP_ENDPOINT no se exporta nada y el servicio funciona igual.
No se guardan datos personales: solo identificadores y el SQL con marcadores (%s), nunca sus valores.
"""
import logging
import os

from opentelemetry import context, propagate, trace
from opentelemetry.trace import SpanKind, Status, StatusCode

tracer = trace.get_tracer("logiandes")
_proveedor = None


def iniciar(servicio):
    global _proveedor
    if not os.environ.get("OTEL_EXPORTER_OTLP_ENDPOINT"):
        return
    from opentelemetry.exporter.otlp.proto.http.trace_exporter import OTLPSpanExporter
    from opentelemetry.sdk.resources import Resource
    from opentelemetry.sdk.trace import TracerProvider
    from opentelemetry.sdk.trace.export import BatchSpanProcessor

    recurso = Resource.create({"service.name": servicio, "service.namespace": "logiandes",
                               "service.instance.id": os.environ.get("HOSTNAME", servicio)})
    _proveedor = TracerProvider(resource=recurso)          # muestreo: OTEL_TRACES_SAMPLER(_ARG)
    _proveedor.add_span_processor(BatchSpanProcessor(OTLPSpanExporter(timeout=3)))
    trace.set_tracer_provider(_proveedor)
    logging.getLogger("opentelemetry").setLevel(logging.CRITICAL)   # sin recolector se pierden trazas, no pedidos


def cerrar():
    """Envía lo pendiente antes de que el proceso salga."""
    if _proveedor:
        _proveedor.force_flush(3000)


def activo():
    return trace.get_current_span().is_recording()


def ids():
    """(trace_id, span_id) en hexadecimal, o ("", "") si no hay traza."""
    c = trace.get_current_span().get_span_context()
    return (f"{c.trace_id:032x}", f"{c.span_id:016x}") if c.is_valid else ("", "")


def traceparent():
    portador = {}
    propagate.inject(portador)
    return portador.get("traceparent")


def desde(cabecera):
    return propagate.extract({"traceparent": cabecera}) if cabecera else context.Context()


def fallo(span, error):
    span.record_exception(error)
    span.set_status(Status(StatusCode.ERROR, type(error).__name__))


def instrumentar_flask(app):
    from flask import g, request
    log = logging.getLogger("http")

    @app.before_request
    def _abrir():
        if request.path.startswith("/salud"):
            return
        ruta = request.url_rule.rule if request.url_rule else "desconocida"
        # Inicio de la traza: el borde elimina cualquier traceparent externo
        g.span = tracer.start_span(f"{request.method} {ruta}", context=context.Context(), kind=SpanKind.SERVER,
                                   attributes={"http.request.method": request.method, "http.route": ruta,
                                               "http.request.id": request.headers.get("X-Request-ID", "")})
        g.ficha = context.attach(trace.set_span_in_context(g.span))

    @app.after_request
    def _anotar(respuesta):
        if "span" in g:
            g.span.set_attribute("http.response.status_code", respuesta.status_code)
            if respuesta.status_code >= 500:
                g.span.set_status(Status(StatusCode.ERROR))
            if ids()[0]:
                respuesta.headers["X-Trace-Id"] = ids()[0]          # el borde lo anota en su registro
            log.info("%s %s %d", request.method, request.path, respuesta.status_code)
        return respuesta

    @app.teardown_request
    def _cerrar(_error):
        if "span" in g:
            context.detach(g.ficha)
            g.span.end()
