"""
Todo lo de RabbitMQ en un solo lugar:
  - conectar()          conexión TLS al clúster (prueba los 3 nodos)
  - relevo_outbox()     publica el outbox con CONFIRMACIONES del broker
  - consumir()          consumidor con ack manual, prefetch acotado, IDEMPOTENCIA,
                        reintentos con espera (5 s / 30 s / 2 min) y DLQ
"""
import contextlib
import json
import logging
import random
import ssl
import threading
import time

import pika
import pika.exceptions

from . import bd, config, estado, metricas, registro, trazas

log = logging.getLogger(__name__)
_activos = {}                      # consumidores en marcha: hilo -> (conexión, canal)


class MensajeInvalido(Exception):
    """Error permanente: reintentar no sirve -> el mensaje va directo a la DLQ."""


# ----------------------------------------------------------------------------- conexión
def conectar():
    contexto = ssl.create_default_context(cafile=config.TLS_CA)   # verifica el certificado del broker
    hosts = config.RABBIT_HOSTS[:]
    random.shuffle(hosts)                                          # reparte clientes entre nodos
    parametros = [
        pika.ConnectionParameters(
            host=h, port=config.RABBIT_PORT, virtual_host=config.RABBIT_VHOST,
            credentials=pika.PlainCredentials(config.RABBIT_USER, config.RABBIT_PASS),
            ssl_options=pika.SSLOptions(contexto, server_hostname=h),
            heartbeat=30, blocked_connection_timeout=60, connection_attempts=1,
        )
        for h in hosts
    ]
    conexion = pika.BlockingConnection(parametros)                 # si un nodo está caído, usa otro
    log.info("Conectado a RabbitMQ por TLS (orden de nodos probado: %s)", ",".join(hosts))
    return conexion


def _propiedades(message_id, correlation_id, tipo, headers=None):
    return pika.BasicProperties(
        message_id=str(message_id), correlation_id=str(correlation_id), type=tipo,
        content_type="application/json", delivery_mode=2,        # 2 = persistente
        app_id=config.SERVICIO, headers=headers or {"version": 1},
    )


# ----------------------------------------------------------------------------- outbox
def _tramo_publicar(traza, tipo, exchange, routing_key):
    if not traza:
        return contextlib.nullcontext()
    return trazas.tracer.start_as_current_span(
        f"publicar {tipo}", context=trazas.desde(traza), kind=trazas.SpanKind.PRODUCER,
        attributes={"messaging.system": "rabbitmq", "messaging.destination.name": exchange,
                    "messaging.rabbitmq.destination.routing_key": routing_key})


def _publicar_lote(canal, tamano=25):
    with bd.transaccion("relevo") as cur:
        cur.execute(
            f"SELECT id, message_id, exchange, routing_key, tipo, cuerpo, traza FROM {config.ESQUEMA}.outbox "
            "WHERE enviado_en IS NULL ORDER BY id LIMIT %s FOR UPDATE SKIP LOCKED",
            (tamano,),
        )
        filas = cur.fetchall()
        if filas:
            # Esta transacción solo anota "ya enviado". Si se perdiera en una caída, el mensaje se reenviaría y el consumidor
            # lo descartaría por message_id: no necesita esperar al disco ni a la réplica. Las de negocio SÍ esperan (RPO 0).
            cur.execute("SET LOCAL synchronous_commit TO off")
        for id_, message_id, exchange, routing_key, tipo, cuerpo, traza in filas:
            # Con confirm_delivery + mandatory, basic_publish espera el ACK del broker
            # (la cola de quórum ya replicó el mensaje en la mayoría de nodos) y lanza
            # excepción si el broker lo rechaza o no hay cola destino.
            cabeceras = {"version": 1}
            with _tramo_publicar(traza, tipo, exchange, routing_key):
                if traza:
                    cabeceras["traceparent"] = trazas.traceparent() or traza    # el contexto cruza RabbitMQ
                canal.basic_publish(
                    exchange=exchange, routing_key=routing_key,
                    body=json.dumps(cuerpo).encode(),
                    properties=_propiedades(message_id, cuerpo["correlation_id"], tipo, cabeceras),
                    mandatory=True,
                )
            cur.execute(f"UPDATE {config.ESQUEMA}.outbox SET enviado_en = now() WHERE id = %s", (id_,))
        return len(filas)


def relevo_outbox():
    """Hilo que publica sin parar los mensajes pendientes del outbox.
    Si algo falla, la transacción se deshace y el lote se reenvía (los consumidores
    descartan el duplicado por message_id): entrega 'al menos una vez'."""
    while True:
        try:
            conexion = conectar()
            canal = conexion.channel()
            canal.confirm_delivery()                               # confirmaciones de publicación
            log.info("Relevo del outbox activo")
            espera = 0.2
            while True:
                if _publicar_lote(canal) == 0:
                    conexion.sleep(espera)                         # mantiene vivos los heartbeats
                    espera = min(espera * 1.5, 0.6)                # sin trabajo, consulta menos a la BD
                else:
                    espera = 0.2
        except Exception as e:  # noqa: BLE001
            log.warning("Relevo del outbox: %s: %s. Reconectando en 2 s", type(e).__name__, e)
            time.sleep(2)


def iniciar_relevo():
    """Arranca config.RELEVOS hilos de relevo en paralelo.
    Cada confirmación de una cola de quórum espera a que la mayoría de nodos escriba el
    mensaje en disco (unos ms). Con un solo hilo el relevo no alcanzaba la tasa de la
    prueba de carga; varios hilos con FOR UPDATE SKIP LOCKED toman filas distintas del
    outbox, así que multiplican el rendimiento sin publicar dos veces la misma fila."""
    for i in range(config.RELEVOS):
        threading.Thread(target=relevo_outbox, name=f"relevo-outbox-{i}", daemon=True).start()


# ----------------------------------------------------------------------------- consumidor
def _reintentar_o_dlq(canal, canal_reintentos, entrega, props, cuerpo, dominio, error):
    headers = dict(props.headers or {})
    intento = int(headers.get("x-reintento", 0))
    if intento >= len(config.ESPERAS_REINTENTO):
        log.error("Mensaje %s agotó %d reintentos -> DLQ (%s)", props.message_id, intento, error)
        canal.basic_reject(entrega.delivery_tag, requeue=False)   # el DLX lo manda a q.<dominio>.dlq
        return
    espera = config.ESPERAS_REINTENTO[intento]
    headers.update({"x-reintento": intento + 1, "x-ultimo-error": str(error)[:200]})
    canal_reintentos.basic_publish(
        exchange=config.EX_REINTENTOS, routing_key=f"{dominio}.{espera}", body=cuerpo,
        properties=_propiedades(props.message_id, props.correlation_id, props.type, headers),
        mandatory=True,
    )
    canal.basic_ack(entrega.delivery_tag)  # solo después de que el broker confirmó la copia de reintento
    log.warning("Error transitorio en %s (%s). Reintento %d en %s",
                props.message_id, error, intento + 1, espera)


def _procesar(canal, canal_reintentos, entrega, props, cuerpo, dominio, manejadores):
    # 1) Validar: un mensaje mal formado nunca va a funcionar -> DLQ directo
    try:
        mensaje = json.loads(cuerpo)
        tipo = props.type or mensaje["tipo"]
        if not props.message_id or tipo not in manejadores:
            raise MensajeInvalido(f"tipo desconocido o sin message_id: {tipo}")
    except (ValueError, KeyError, MensajeInvalido) as e:
        log.error("Mensaje inválido -> DLQ: %s", e)
        metricas.MENSAJES.labels("dlq").inc()
        canal.basic_reject(entrega.delivery_tag, requeue=False)
        return

    # 2) Procesar, dentro de la traza que trae el mensaje
    with trazas.tracer.start_as_current_span(
            f"procesar {tipo}", context=trazas.desde((props.headers or {}).get("traceparent")),
            kind=trazas.SpanKind.CONSUMER,
            attributes={"messaging.system": "rabbitmq", "messaging.destination.name": f"q.{dominio}",
                        "messaging.message.id": props.message_id, "logiandes.pedido_id": str(props.correlation_id),
                        "logiandes.reintento": int((props.headers or {}).get("x-reintento", 0))}) as tramo:
        _aplicar(canal, canal_reintentos, entrega, props, cuerpo, dominio, manejadores, mensaje, tipo, tramo)


def _aplicar(canal, canal_reintentos, entrega, props, cuerpo, dominio, manejadores, mensaje, tipo, tramo):
    # Procesar de forma IDEMPOTENTE: el message_id se registra en la MISMA
    #    transacción que el efecto de negocio. Si ya existía, es un duplicado.
    try:
        with bd.transaccion() as cur:
            cur.execute(
                f"INSERT INTO {config.ESQUEMA}.mensajes_procesados (message_id, tipo) "
                "VALUES (%s, %s) ON CONFLICT DO NOTHING",
                (props.message_id, tipo),
            )
            if cur.rowcount == 1:
                manejadores[tipo](cur, mensaje)                   # efecto de negocio (+ outbox)
            else:
                cur.execute(
                    f"INSERT INTO {config.ESQUEMA}.duplicados_descartados (message_id, tipo) VALUES (%s, %s)",
                    (props.message_id, tipo),
                )
                log.info("Duplicado descartado: %s (%s)", props.message_id, tipo)
        canal.basic_ack(entrega.delivery_tag)                      # ack SOLO tras el COMMIT
        metricas.MENSAJES.labels("ok").inc()
        metricas.observar_edad(mensaje.get("ocurrido_en"))
        log.info("%s procesado (pedido %s)", tipo, props.correlation_id)
    except MensajeInvalido as e:
        trazas.fallo(tramo, e)
        log.error("Error permanente -> DLQ: %s", e)
        metricas.MENSAJES.labels("dlq").inc()
        canal.basic_reject(entrega.delivery_tag, requeue=False)
    except Exception as e:  # noqa: BLE001  (errores transitorios: BD, red, proveedor externo...)
        trazas.fallo(tramo, e)
        _reintentar_o_dlq(canal, canal_reintentos, entrega, props, cuerpo, dominio, e)
        metricas.MENSAJES.labels("reintento").inc()


def _consumir_uno(cola, dominio, manejadores):
    """Un consumidor de q.<dominio>; si se cae la conexión, reconecta a otro nodo.
    Los mensajes sin ack se vuelven a entregar y la idempotencia evita efectos dobles."""
    while not estado.drenando.is_set():
        consumiendo = False
        try:
            conexion = conectar()
            canal = conexion.channel()
            canal.basic_qos(prefetch_count=config.PREFETCH)        # prefetch acotado
            canal_reintentos = conexion.channel()
            canal_reintentos.confirm_delivery()

            def al_recibir(ch, entrega, props, cuerpo):
                _procesar(ch, canal_reintentos, entrega, props, cuerpo, dominio, manejadores)

            canal.basic_consume(queue=cola, on_message_callback=al_recibir, auto_ack=False)
            log.info("Consumiendo %s (prefetch=%d)", cola, config.PREFETCH)
            _activos[threading.get_ident()] = (conexion, canal)
            estado.consumidor(+1)
            consumiendo = True
            canal.start_consuming()                                # vuelve si detener_consumidores() lo pide
            conexion.close()
        except Exception as e:  # noqa: BLE001
            log.warning("Consumidor %s: %s: %s. Reconectando en 2 s", cola, type(e).__name__, e)
            time.sleep(2)
        finally:
            _activos.pop(threading.get_ident(), None)
            if consumiendo:
                estado.consumidor(-1)


def detener_consumidores():
    """Cierre ordenado: cancela los consumidores; lo no confirmado vuelve a la cola para otro Pod."""
    for conexion, canal in list(_activos.values()):
        try:
            conexion.add_callback_threadsafe(canal.stop_consuming)
        except Exception as e:  # noqa: BLE001
            log.warning("No se pudo detener un consumidor: %s", e)


def consumir(dominio, manejadores):
    """Arranca config.CONSUMIDORES consumidores en paralelo sobre q.<dominio>
    (patrón competing consumers) y se queda esperando para siempre.
    Es seguro: cada mensaje lo recibe un solo consumidor, la idempotencia descarta
    reentregas y el orquestador bloquea la fila de la saga (FOR UPDATE)."""
    cola = f"q.{dominio}"
    hilos = [threading.Thread(target=_consumir_uno, args=(cola, dominio, manejadores),
                              name=f"consumidor-{dominio}-{i}", daemon=True)
             for i in range(config.CONSUMIDORES)]
    for h in hilos:
        h.start()
    for h in hilos:
        h.join()
    while True:                        # drenando: el relevo del outbox sigue hasta que el cierre termine
        time.sleep(1)


def configurar_logs():
    registro.configurar()
    trazas.iniciar(config.SERVICIO)
