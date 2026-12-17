"""
Consumidor de FACTURACIÓN (idempotente).
  ReservarCredito (T2): si el valor supera el cupo -> CreditoRechazado; si no, emite factura -> CreditoReservado
  LiberarCredito  (C2): compensación, anula la factura -> CreditoLiberado

PROB_FALLO_TRANSITORIO simula caídas del proveedor externo para ejercitar los reintentos.
"""
import logging
import os
import random

from comun import bd, config, estado, mensajeria, metricas
from comun.salud import iniciar_salud

log = logging.getLogger("facturacion")
LIMITE_CREDITO = float(os.environ.get("LIMITE_CREDITO", "20000"))
PROB_FALLO_TRANSITORIO = float(os.environ.get("PROB_FALLO_TRANSITORIO", "0.05"))


class ErrorTransitorio(Exception):
    pass


def reservar_credito(cur, msg):
    if random.random() < PROB_FALLO_TRANSITORIO:
        raise ErrorTransitorio("proveedor de facturación electrónica no responde (simulado)")
    d = msg["datos"]
    if float(d["valor"]) > LIMITE_CREDITO:
        bd.agregar_al_outbox(cur, config.EX_EVENTOS, "credito.rechazado", "CreditoRechazado",
                             {"pedido_id": d["pedido_id"],
                              "motivo": f"Cupo de crédito insuficiente (valor {d['valor']} > {LIMITE_CREDITO:.0f})"},
                             d["pedido_id"])
        return
    cur.execute(
        "INSERT INTO facturacion.facturas (pedido_id, valor, estado) VALUES (%s, %s, 'EMITIDA') "
        "RETURNING factura_id",
        (d["pedido_id"], d["valor"]),
    )
    factura_id = cur.fetchone()[0]
    bd.agregar_al_outbox(cur, config.EX_EVENTOS, "credito.reservado", "CreditoReservado",
                         {"pedido_id": d["pedido_id"], "factura_id": factura_id}, d["pedido_id"])


def liberar_credito(cur, msg):                                    # compensación C2
    d = msg["datos"]
    cur.execute(
        "UPDATE facturacion.facturas SET estado = 'ANULADA', actualizada_en = now() "
        "WHERE pedido_id = %s AND estado = 'EMITIDA'",
        (d["pedido_id"],),
    )
    bd.agregar_al_outbox(cur, config.EX_EVENTOS, "credito.liberado", "CreditoLiberado",
                         {"pedido_id": d["pedido_id"]}, d["pedido_id"])


if __name__ == "__main__":
    mensajeria.configurar_logs()
    estado.cierre_ordenado(mensajeria.detener_consumidores)
    metricas.iniciar_metricas()
    bd.iniciar()
    iniciar_salud()                     # /salud en el puerto 8081 (sondas y prueba de políticas)
    mensajeria.iniciar_relevo()
    mensajeria.consumir("facturacion", {"ReservarCredito": reservar_credito,
                                        "LiberarCredito": liberar_credito})
