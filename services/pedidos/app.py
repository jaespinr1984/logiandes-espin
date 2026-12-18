"""
Servicio de PEDIDOS (productor).
  - POST /api/pedidos -> guarda el pedido (PENDIENTE) y el evento PedidoCreado en el OUTBOX,
                         en UNA sola transacción (nada de "escritura dual").
  - GET  /api/pedidos, GET /api/pedidos/<id> -> consultas.
  - Consume q.pedidos: comandos ConfirmarPedido / CancelarPedido del orquestador (pasos T4 y C1).

Tarea 6: con AUTH_REQUERIDA=true cada endpoint exige un JWT de Keycloak válido y un rol:
  - crear pedido: cliente-corporativo o despachador
  - consultar:    cliente-corporativo, despachador o auditor
Las rutas sin /api (de la Tarea 5) siguen funcionando para docker-compose.
"""
import logging
import os
import threading
import uuid

import psycopg2
from flask import Flask, jsonify, request

from comun import bd, config, estado, mensajeria, metricas, trazas
from comun.seguridad import precargar_claves, requiere_rol

log = logging.getLogger("pedidos")
app = Flask(__name__)
metricas.instrumentar_flask(app)
trazas.instrumentar_flask(app)
# Con sobrecarga, una solicitud espera como mucho esto por una conexión; después recibe 503 y puede reintentar. Sin este
# tope el servicio seguía trabajando para clientes que ya se habían ido y la API entera se bloqueaba (prueba del 17/12).
ESPERA_MAXIMA = float(os.environ.get("ESPERA_MAXIMA", "1.5"))
CAMPOS = ("cliente", "origen", "destino", "peso_kg", "valor")
OPCIONALES = ("direccion_entrega", "observaciones")
ESCRITURA = ("cliente-corporativo", "despachador")
LECTURA = ("cliente-corporativo", "despachador", "auditor")


@app.errorhandler(psycopg2.OperationalError)
@app.errorhandler(psycopg2.InterfaceError)
def bd_no_disponible(e):
    """Durante un failover de la base (~30 s) se responde 503 con Retry-After: el cliente sabe que puede reintentar.
    Solo un 201 garantiza que el pedido quedó guardado (en el primario y en una réplica)."""
    log.warning("Base de datos no disponible: %s", type(e).__name__)
    return jsonify(error="servicio no disponible temporalmente"), 503, {"Retry-After": "5"}


@app.errorhandler(bd.Saturado)
def saturado(_e):
    metricas.RECHAZADAS.inc()
    return jsonify(error="servicio saturado, reintente"), 503, {"Retry-After": "2"}


@app.post("/pedidos")
@app.post("/api/pedidos")
@requiere_rol(*ESCRITURA)
def crear_pedido():
    datos = request.get_json(silent=True) or {}
    faltan = [c for c in CAMPOS if c not in datos]
    if faltan:
        return jsonify(error=f"faltan campos: {faltan}"), 400

    pedido_id = str(uuid.uuid4())
    trazas.trace.get_current_span().set_attribute("logiandes.pedido_id", pedido_id)
    with bd.transaccion(espera=ESPERA_MAXIMA) as cur:                                   # T1: crear pedido
        cur.execute(
            "INSERT INTO pedidos.pedidos (pedido_id, cliente, origen, destino, peso_kg, valor, estado, "
            "direccion_entrega, observaciones) VALUES (%s, %s, %s, %s, %s, %s, 'PENDIENTE', %s, %s)",
            (pedido_id, datos["cliente"], datos["origen"], datos["destino"], datos["peso_kg"], datos["valor"],
             datos.get("direccion_entrega"), datos.get("observaciones")),
        )
        evento = {"pedido_id": pedido_id, **{c: datos[c] for c in CAMPOS}}
        bd.agregar_al_outbox(cur, config.EX_EVENTOS, "pedido.creado", "PedidoCreado", evento, pedido_id)
    return jsonify(pedido_id=pedido_id, estado="PENDIENTE"), 201


@app.get("/api/pedidos")
@requiere_rol(*LECTURA)
def listar_pedidos():
    with bd.transaccion(espera=ESPERA_MAXIMA) as cur:
        cur.execute("SELECT pedido_id, cliente, destino, estado FROM pedidos.pedidos "
                    "ORDER BY creado_en DESC LIMIT 20")
        filas = cur.fetchall()
    return jsonify([{"pedido_id": str(p), "cliente": c, "destino": d, "estado": e} for p, c, d, e in filas])


@app.get("/pedidos/<pedido_id>")
@app.get("/api/pedidos/<pedido_id>")
@requiere_rol(*LECTURA)
def ver_pedido(pedido_id):
    try:
        uuid.UUID(pedido_id)
    except ValueError:
        return jsonify(error="pedido_id inválido"), 400
    with bd.transaccion(espera=ESPERA_MAXIMA) as cur:
        cur.execute("SELECT estado, motivo FROM pedidos.pedidos WHERE pedido_id = %s", (pedido_id,))
        fila = cur.fetchone()
    if not fila:
        return jsonify(error="no existe"), 404
    return jsonify(pedido_id=pedido_id, estado=fila[0], motivo=fila[1])


@app.get("/salud")
@app.get("/salud/<tipo>")                                          # inicio | listo | vida (Tarea 7)
def salud(tipo=""):
    codigo, texto = estado.evaluar(request.path)
    return jsonify(estado=texto), codigo


# ------------------------------------------------------------------ comandos del orquestador
def confirmar_pedido(cur, msg):                                     # T4 (paso pivote)
    d = msg["datos"]
    cur.execute(
        "UPDATE pedidos.pedidos SET estado = 'CONFIRMADO', actualizado_en = now() "
        "WHERE pedido_id = %s AND estado = 'PENDIENTE'",
        (d["pedido_id"],),
    )
    if cur.rowcount == 1:
        bd.agregar_al_outbox(cur, config.EX_EVENTOS, "pedido.confirmado", "PedidoConfirmado",
                             {"pedido_id": d["pedido_id"], "cliente": d.get("cliente"),
                              "vehiculo": d.get("vehiculo"), "factura_id": d.get("factura_id")},
                             d["pedido_id"])
    else:
        log.warning("ConfirmarPedido ignorado: %s no está PENDIENTE", d["pedido_id"])


def cancelar_pedido(cur, msg):                                      # C1 (compensación)
    d = msg["datos"]
    cur.execute(
        "UPDATE pedidos.pedidos SET estado = 'CANCELADO', motivo = %s, actualizado_en = now() "
        "WHERE pedido_id = %s AND estado = 'PENDIENTE'",
        (d.get("motivo"), d["pedido_id"]),
    )
    if cur.rowcount == 1:
        bd.agregar_al_outbox(cur, config.EX_EVENTOS, "pedido.cancelado", "PedidoCancelado",
                             {"pedido_id": d["pedido_id"], "cliente": d.get("cliente"),
                              "motivo": d.get("motivo")},
                             d["pedido_id"])
    else:
        log.warning("CancelarPedido ignorado: %s no está PENDIENTE", d["pedido_id"])


if __name__ == "__main__":
    mensajeria.configurar_logs()
    estado.cierre_ordenado(mensajeria.detener_consumidores)
    metricas.iniciar_metricas()
    precargar_claves()
    bd.iniciar()
    mensajeria.iniciar_relevo()
    threading.Thread(
        target=mensajeria.consumir,
        args=("pedidos", {"ConfirmarPedido": confirmar_pedido, "CancelarPedido": cancelar_pedido}),
        daemon=True,
    ).start()
    app.run(host="0.0.0.0", port=8080, threaded=True)
