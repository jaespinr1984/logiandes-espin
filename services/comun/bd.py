"""Acceso a PostgreSQL: transacciones y escritura en el outbox."""
import contextlib
import datetime
import json
import logging
import select
import threading
import time
import uuid

import psycopg2
import psycopg2.extensions
import psycopg2.pool

from . import config, estado, metricas, trazas

log = logging.getLogger(__name__)

# Tarea 7: al escalar, conexiones totales = réplicas x MAX_CONEXIONES (deben caber en max_connections)
MAX_CONEXIONES = config.MAX_CONEXIONES
_pool = None
_lock = threading.Lock()
_cupos = threading.BoundedSemaphore(MAX_CONEXIONES)  # espera en vez de fallar si el pool está lleno


def _obtener_pool():
    global _pool
    with _lock:
        while _pool is None:
            try:
                # mínimo = máximo: psycopg2 CIERRA al devolverlas las conexiones que pasan del mínimo. Con
                # mínimo 1, casi cada transacción abría una conexión nueva (autenticación incluida) y
                # PostgreSQL gastaba ahí la CPU: bajo carga la API colapsaba (Tarea 7).
                _pool = psycopg2.pool.ThreadedConnectionPool(MAX_CONEXIONES, MAX_CONEXIONES, config.DB_DSN)
                estado.bd_lista()
            except psycopg2.OperationalError as e:
                log.warning("PostgreSQL no disponible (%s); reintentando en 2 s", e)
                time.sleep(2)
    return _pool


def iniciar():
    """Abre el pool en segundo plano al arrancar (lo espera la startupProbe)."""
    threading.Thread(target=_obtener_pool, name="inicio-bd", daemon=True).start()


def _viva(con):
    """Tras un failover HAProxy cierra las conexiones del primario caído. Una conexión en reposo con algo
    que leer está cerrada por el otro extremo: se detecta sin gastar una consulta de prueba."""
    return not con.closed and not select.select([con.fileno()], [], [], 0)[0]


def _tomar(pool):
    """Conexión sana del pool; descarta las muertas (como mucho, todas las del pool)."""
    for _ in range(MAX_CONEXIONES):
        con = pool.getconn()
        if _viva(con):
            return con
        pool.putconn(con, close=True)
    return pool.getconn()


class _Cursor(psycopg2.extensions.cursor):
    """Un tramo por sentencia, solo dentro de una traza (el sondeo del outbox no genera ninguna)."""

    def execute(self, sql, vars=None):
        if not trazas.activo():
            return super().execute(sql, vars)
        palabras = sql.split()
        tabla = next((palabras[i + 1] for i, p in enumerate(palabras[:-1]) if p in ("INTO", "FROM", "UPDATE")), "")
        with trazas.tracer.start_as_current_span(f"{palabras[0]} {tabla}".strip(), kind=trazas.SpanKind.CLIENT,
                                                 attributes={"db.system": "postgresql", "db.query.text": sql}):
            return super().execute(sql, vars)


class Saturado(Exception):
    """No hay una conexión libre a tiempo: es mejor rechazar ya que hacer esperar a todos."""


@contextlib.contextmanager
def _cupo(espera):
    if not _cupos.acquire(timeout=espera):
        raise Saturado()
    try:
        yield
    finally:
        _cupos.release()


@contextlib.contextmanager
def transaccion(operacion="negocio", espera=None):
    """Abre una transacción: COMMIT si todo va bien, ROLLBACK si hay excepción."""
    pool = _obtener_pool()
    with _cupo(espera):
        con = _tomar(pool)
        t0 = time.perf_counter()
        try:
            with con.cursor(cursor_factory=_Cursor) as cur:
                yield cur
            if trazas.activo():            # el COMMIT espera a que una réplica confirme (RPO 0): conviene verlo
                with trazas.tracer.start_as_current_span("COMMIT", kind=trazas.SpanKind.CLIENT,
                                                         attributes={"db.system": "postgresql"}):
                    con.commit()
            else:
                con.commit()
            metricas.BD.labels(operacion).observe(time.perf_counter() - t0)
        except BaseException:
            with contextlib.suppress(psycopg2.Error):      # conexión caída: no ocultar el error original
                con.rollback()
            raise
        finally:
            pool.putconn(con, close=bool(con.closed))


def agregar_al_outbox(cur, exchange, routing_key, tipo, datos, correlation_id):
    """Guarda un mensaje en el outbox DENTRO de la transacción de negocio actual.
    El relevo (relevo_outbox) lo publicará después con confirmación del broker."""
    message_id = str(uuid.uuid4())
    cuerpo = {
        "message_id": message_id,
        "tipo": tipo,
        "version": 1,
        "correlation_id": str(correlation_id),
        "productor": config.SERVICIO,
        "ocurrido_en": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "datos": datos,
    }
    cur.execute(
        f"INSERT INTO {config.ESQUEMA}.outbox (message_id, exchange, routing_key, tipo, cuerpo, traza) "
        "VALUES (%s, %s, %s, %s, %s, %s)",
        (message_id, exchange, routing_key, tipo, json.dumps(cuerpo, default=str), trazas.traceparent()),
    )
    return message_id
