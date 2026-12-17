"""
ORQUESTADOR de la SAGA del pedido (máquina de estados persistida en PostgreSQL).

  T1 Crear pedido ──> T2 Reservar crédito ──> T3 Asignar vehículo ──> T4 Confirmar pedido
                         │ falla                  │ falla
                         ▼                        ▼
                   C1 Cancelar pedido  <── C2 Liberar crédito

Cada evento recibido hace UNA transición: actualiza la saga, guarda el historial y
deja el siguiente comando en el outbox, todo en la misma transacción.
"""
import json
import logging

from psycopg2.extras import Json

from comun import bd, config, estado, mensajeria, metricas
from comun.salud import iniciar_salud

log = logging.getLogger("orquestador")

# (estado actual, evento recibido) -> (estado nuevo, comando a enviar)
TRANSICIONES = {
    ("INICIO",              "PedidoCreado"):         ("RESERVANDO_CREDITO",  "ReservarCredito"),   # T2
    ("RESERVANDO_CREDITO",  "CreditoReservado"):     ("ASIGNANDO_VEHICULO",  "AsignarVehiculo"),   # T3
    ("RESERVANDO_CREDITO",  "CreditoRechazado"):     ("CANCELANDO",          "CancelarPedido"),    # C1
    ("ASIGNANDO_VEHICULO",  "VehiculoAsignado"):     ("CONFIRMANDO",         "ConfirmarPedido"),   # T4
    ("ASIGNANDO_VEHICULO",  "VehiculoNoDisponible"): ("COMPENSANDO_CREDITO", "LiberarCredito"),    # C2
    ("COMPENSANDO_CREDITO", "CreditoLiberado"):      ("CANCELANDO",          "CancelarPedido"),    # C1
    ("CONFIRMANDO",         "PedidoConfirmado"):     ("CONFIRMADO",          None),                # final
    ("CANCELANDO",          "PedidoCancelado"):      ("CANCELADO",           None),                # final
}

# comando -> routing key en el exchange de comandos
DESTINO_COMANDO = {
    "ReservarCredito": "facturacion.reservar_credito",
    "LiberarCredito":  "facturacion.liberar_credito",
    "AsignarVehiculo": "rastreo.asignar_vehiculo",
    "LiberarVehiculo": "rastreo.liberar_vehiculo",
    "ConfirmarPedido": "pedidos.confirmar",
    "CancelarPedido":  "pedidos.cancelar",
}


def manejar_evento(cur, msg):
    tipo, datos = msg["tipo"], msg["datos"]
    saga_id = datos["pedido_id"]

    if tipo == "PedidoCreado":                                  # nace la saga
        cur.execute(
            "INSERT INTO orquestador.sagas (saga_id, estado, datos) VALUES (%s, 'INICIO', %s) "
            "ON CONFLICT DO NOTHING",
            (saga_id, Json(datos)),
        )

    cur.execute("SELECT estado, datos, motivo FROM orquestador.sagas WHERE saga_id = %s FOR UPDATE",
                (saga_id,))
    fila = cur.fetchone()
    if not fila:
        log.warning("Evento %s para saga inexistente %s: ignorado", tipo, saga_id)
        return
    estado, datos_saga, motivo = fila
    if isinstance(datos_saga, str):
        datos_saga = json.loads(datos_saga)

    transicion = TRANSICIONES.get((estado, tipo))
    if not transicion:
        log.warning("Transición no válida (%s + %s) en saga %s: ignorada", estado, tipo, saga_id)
        return
    nuevo_estado, comando = transicion

    # Acumula los datos útiles de la respuesta (vehículo, factura, motivo de fallo...)
    motivo = datos.get("motivo") or motivo
    datos_saga.update({k: v for k, v in datos.items() if k != "motivo"})

    cur.execute(
        "UPDATE orquestador.sagas SET estado = %s, datos = %s, motivo = %s, actualizada_en = now() "
        "WHERE saga_id = %s",
        (nuevo_estado, Json(datos_saga), motivo, saga_id),
    )
    cur.execute(
        "INSERT INTO orquestador.saga_historial (saga_id, estado_anterior, estado_nuevo, evento, comando_enviado) "
        "VALUES (%s, %s, %s, %s, %s)",
        (saga_id, estado, nuevo_estado, tipo, comando),
    )
    if comando:
        bd.agregar_al_outbox(cur, config.EX_COMANDOS, DESTINO_COMANDO[comando], comando,
                             {**datos_saga, "motivo": motivo}, saga_id)


EVENTOS = ["PedidoCreado", "CreditoReservado", "CreditoRechazado", "CreditoLiberado",
           "VehiculoAsignado", "VehiculoNoDisponible", "VehiculoLiberado",
           "PedidoConfirmado", "PedidoCancelado"]

if __name__ == "__main__":
    mensajeria.configurar_logs()
    estado.cierre_ordenado(mensajeria.detener_consumidores)
    metricas.iniciar_metricas()
    bd.iniciar()
    iniciar_salud()                     # /salud en el puerto 8081 (sondas y prueba de políticas)
    mensajeria.iniciar_relevo()
    mensajeria.consumir("orquestador", {e: manejar_evento for e in EVENTOS})
