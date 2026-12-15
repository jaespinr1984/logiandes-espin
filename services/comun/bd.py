"""Acceso a PostgreSQL: transacciones y escritura en el outbox."""
import contextlib
import datetime
import json
import logging
import threading
import time
import uuid

import psycopg2
import psycopg2.pool

from . import config

log = logging.getLogger(__name__)

MAX_CONEXIONES = 20
_pool = None
_lock = threading.Lock()
_cupos = threading.BoundedSemaphore(MAX_CONEXIONES)  # espera en vez de fallar si el pool está lleno


def _obtener_pool():
    global _pool
    with _lock:
        while _pool is None:
            try:
                _pool = psycopg2.pool.ThreadedConnectionPool(1, MAX_CONEXIONES, config.DB_DSN)
            except psycopg2.OperationalError as e:
                log.warning("PostgreSQL no disponible (%s); reintentando en 2 s", e)
                time.sleep(2)
    return _pool


@contextlib.contextmanager
def transaccion():
    """Abre una transacción: COMMIT si todo va bien, ROLLBACK si hay excepción."""
    pool = _obtener_pool()
    with _cupos:
        con = pool.getconn()
        try:
            with con:                      # commit / rollback automático
                with con.cursor() as cur:
                    yield cur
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
        f"INSERT INTO {config.ESQUEMA}.outbox (message_id, exchange, routing_key, tipo, cuerpo) "
        "VALUES (%s, %s, %s, %s, %s)",
        (message_id, exchange, routing_key, tipo, json.dumps(cuerpo, default=str)),
    )
    return message_id
