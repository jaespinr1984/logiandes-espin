# Catálogo de eventos y comandos · Flujo de pedido (v1)

Todos los mensajes comparten el mismo **sobre** (envelope), en JSON:

```json
{
  "message_id": "uuid único (clave de idempotencia)",
  "tipo": "PedidoCreado",
  "version": 1,
  "correlation_id": "pedido_id (= id de la SAGA)",
  "productor": "pedidos",
  "ocurrido_en": "2026-12-14T21:00:00+00:00",
  "datos": { "...": "específico de cada mensaje" }
}
```

Propiedades AMQP: `message_id`, `correlation_id`, `type` = tipo, `delivery_mode = 2` (persistente),
`content_type = application/json`, header `version = 1`.

**Evento** = algo que ya pasó (en pasado; exchange `logiandes.eventos`, topic).
**Comando** = una orden a un servicio concreto (en infinitivo; exchange `logiandes.comandos`, topic).

## Eventos

| Evento (v1) | Routing key | Productor | Consumidores | `datos` |
|---|---|---|---|---|
| PedidoCreado | `pedido.creado` | pedidos | orquestador | pedido_id, cliente, origen, destino, peso_kg, valor |
| CreditoReservado | `credito.reservado` | facturación | orquestador | pedido_id, factura_id |
| CreditoRechazado | `credito.rechazado` | facturación | orquestador | pedido_id, motivo |
| CreditoLiberado | `credito.liberado` | facturación | orquestador | pedido_id |
| VehiculoAsignado | `vehiculo.asignado` | rastreo | orquestador | pedido_id, vehiculo |
| VehiculoNoDisponible | `vehiculo.no_disponible` | rastreo | orquestador | pedido_id, motivo |
| VehiculoLiberado | `vehiculo.liberado` | rastreo | orquestador | pedido_id |
| PedidoConfirmado | `pedido.confirmado` | pedidos | orquestador, notificaciones | pedido_id, cliente, vehiculo, factura_id |
| PedidoCancelado | `pedido.cancelado` | pedidos | orquestador, notificaciones | pedido_id, cliente, motivo |

## Comandos (los envía siempre el orquestador)

| Comando (v1) | Routing key | Consumidor | Paso de la SAGA |
|---|---|---|---|
| ReservarCredito | `facturacion.reservar_credito` | facturación | T2 |
| AsignarVehiculo | `rastreo.asignar_vehiculo` | rastreo | T3 |
| ConfirmarPedido | `pedidos.confirmar` | pedidos | T4 (pivote) |
| LiberarCredito | `facturacion.liberar_credito` | facturación | C2 (compensación) |
| LiberarVehiculo | `rastreo.liberar_vehiculo` | rastreo | C3 (compensación) |
| CancelarPedido | `pedidos.cancelar` | pedidos | C1 (compensación) |

Los comandos llevan en `datos` los datos acumulados de la SAGA (pedido_id, cliente, valor,
peso_kg, vehiculo, factura_id…) y `motivo` cuando es una compensación.

## Esquemas JSON

Los esquemas formales (JSON Schema, draft 2020-12) están en [`esquemas-v1.json`](esquemas-v1.json).

## Versionado

- Cambios compatibles (agregar un campo opcional) → se mantiene `version: 1`.
- Cambios incompatibles (renombrar/quitar campos) → `version: 2` y se publican ambas versiones
  durante la transición; los consumidores leen el header `version`.
