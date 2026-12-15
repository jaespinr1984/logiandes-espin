"""
Servicio de PEDIDOS (productor).
  - POST /pedidos  -> guarda el pedido (PENDIENTE) y el evento PedidoCreado en el OUTBOX,
                      en UNA sola transacción (nada de "escritura dual").
  - Consume q.pedidos: comandos ConfirmarPedido / CancelarPedido del orquestador (pasos T4 y C1).
"""
import logging
import threading
import uuid

from flask import Flask, jsonify, request

from comun import bd, config, mensajeria

log = logging.getLogger("pedidos")
app = Flask(__name__)
CAMPOS = ("cliente", "origen", "destino", "peso_kg", "valor")


@app.post("/pedidos")
def crear_pedido():
    datos = request.get_json(silent=True) or {}
    faltan = [c for c in CAMPOS if c not in datos]
    if faltan:
        return jsonify(error=f"faltan campos: {faltan}"), 400

    pedido_id = str(uuid.uuid4())
    with bd.transaccion() as cur:                                   # T1: crear pedido
        cur.execute(
            "INSERT INTO pedidos.pedidos (pedido_id, cliente, origen, destino, peso_kg, valor, estado) "
            "VALUES (%s, %s, %s, %s, %s, %s, 'PENDIENTE')",
            (pedido_id, datos["cliente"], datos["origen"], datos["destino"], datos["peso_kg"], datos["valor"]),
        )
        evento = {"pedido_id": pedido_id, **{c: datos[c] for c in CAMPOS}}
        bd.agregar_al_outbox(cur, config.EX_EVENTOS, "pedido.creado", "PedidoCreado", evento, pedido_id)
    return jsonify(pedido_id=pedido_id, estado="PENDIENTE"), 201


@app.get("/pedidos/<pedido_id>")
def ver_pedido(pedido_id):
    with bd.transaccion() as cur:
        cur.execute("SELECT estado, motivo FROM pedidos.pedidos WHERE pedido_id = %s", (pedido_id,))
        fila = cur.fetchone()
    if not fila:
        return jsonify(error="no existe"), 404
    return jsonify(pedido_id=pedido_id, estado=fila[0], motivo=fila[1])


@app.get("/salud")
def salud():
    return jsonify(estado="ok")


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
    mensajeria.iniciar_relevo()
    threading.Thread(
        target=mensajeria.consumir,
        args=("pedidos", {"ConfirmarPedido": confirmar_pedido, "CancelarPedido": cancelar_pedido}),
        daemon=True,
    ).start()
    app.run(host="0.0.0.0", port=8080, threaded=True)
