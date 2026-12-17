"""
Consumidor de RASTREO (idempotente).
  AsignarVehiculo (T3): si el peso supera la capacidad de la flota -> VehiculoNoDisponible
                        (dispara la compensación); si no, asigna un vehículo -> VehiculoAsignado
  LiberarVehiculo (C3): compensación disponible para fallos posteriores a T3 -> VehiculoLiberado
"""
import hashlib
import logging
import os

from comun import bd, config, estado, mensajeria, metricas
from comun.salud import iniciar_salud

log = logging.getLogger("rastreo")
CAPACIDAD_MAX_KG = float(os.environ.get("CAPACIDAD_MAX_KG", "8000"))
TAMANO_FLOTA = 50


def asignar_vehiculo(cur, msg):
    d = msg["datos"]
    if float(d["peso_kg"]) > CAPACIDAD_MAX_KG:
        bd.agregar_al_outbox(cur, config.EX_EVENTOS, "vehiculo.no_disponible", "VehiculoNoDisponible",
                             {"pedido_id": d["pedido_id"],
                              "motivo": f"No hay vehículo disponible para {d['peso_kg']} kg"},
                             d["pedido_id"])
        return
    numero = int(hashlib.md5(d["pedido_id"].encode()).hexdigest(), 16) % TAMANO_FLOTA + 1
    vehiculo = f"VH-{numero:03d}"
    cur.execute(
        "INSERT INTO rastreo.asignaciones (pedido_id, vehiculo, estado) VALUES (%s, %s, 'ASIGNADO')",
        (d["pedido_id"], vehiculo),
    )
    bd.agregar_al_outbox(cur, config.EX_EVENTOS, "vehiculo.asignado", "VehiculoAsignado",
                         {"pedido_id": d["pedido_id"], "vehiculo": vehiculo}, d["pedido_id"])


def liberar_vehiculo(cur, msg):                                   # compensación C3
    d = msg["datos"]
    cur.execute(
        "UPDATE rastreo.asignaciones SET estado = 'LIBERADO', actualizada_en = now() "
        "WHERE pedido_id = %s AND estado = 'ASIGNADO'",
        (d["pedido_id"],),
    )
    bd.agregar_al_outbox(cur, config.EX_EVENTOS, "vehiculo.liberado", "VehiculoLiberado",
                         {"pedido_id": d["pedido_id"]}, d["pedido_id"])


if __name__ == "__main__":
    mensajeria.configurar_logs()
    estado.cierre_ordenado(mensajeria.detener_consumidores)
    metricas.iniciar_metricas()
    bd.iniciar()
    iniciar_salud()                     # /salud en el puerto 8081 (sondas y prueba de políticas)
    mensajeria.iniciar_relevo()
    mensajeria.consumir("rastreo", {"AsignarVehiculo": asignar_vehiculo,
                                    "LiberarVehiculo": liberar_vehiculo})
