"""
Consumidor de NOTIFICACIONES (idempotente).
Escucha PedidoConfirmado y PedidoCancelado y "envía" (registra) un aviso al cliente.
No publica nada, por eso no necesita relevo de outbox.
"""
from comun import bd, estado, mensajeria, metricas
from comun.salud import iniciar_salud


def notificar(cur, msg):
    d = msg["datos"]
    if msg["tipo"] == "PedidoConfirmado":
        texto = f"Hola {d.get('cliente')}, tu pedido fue confirmado. Vehículo asignado: {d.get('vehiculo')}."
    else:
        texto = f"Hola {d.get('cliente')}, tu pedido fue cancelado. Motivo: {d.get('motivo')}."
    cur.execute(
        "INSERT INTO notificaciones.notificaciones (pedido_id, tipo, mensaje) VALUES (%s, %s, %s)",
        (d["pedido_id"], msg["tipo"], texto),
    )


if __name__ == "__main__":
    mensajeria.configurar_logs()
    estado.cierre_ordenado(mensajeria.detener_consumidores)
    metricas.iniciar_metricas()
    bd.iniciar()
    iniciar_salud()                     # /salud en el puerto 8081 (sondas y prueba de políticas)
    mensajeria.consumir("notificaciones", {"PedidoConfirmado": notificar, "PedidoCancelado": notificar})
