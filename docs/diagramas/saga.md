# SAGA del flujo de pedido

## Diagrama de estados (máquina de estados del orquestador)

```mermaid
stateDiagram-v2
  [*] --> RESERVANDO_CREDITO: PedidoCreado / ReservarCredito (T2)
  RESERVANDO_CREDITO --> ASIGNANDO_VEHICULO: CreditoReservado / AsignarVehiculo (T3)
  RESERVANDO_CREDITO --> CANCELANDO: CreditoRechazado / CancelarPedido (C1)
  ASIGNANDO_VEHICULO --> CONFIRMANDO: VehiculoAsignado / ConfirmarPedido (T4)
  ASIGNANDO_VEHICULO --> COMPENSANDO_CREDITO: VehiculoNoDisponible / LiberarCredito (C2)
  COMPENSANDO_CREDITO --> CANCELANDO: CreditoLiberado / CancelarPedido (C1)
  CONFIRMANDO --> CONFIRMADO: PedidoConfirmado
  CANCELANDO --> CANCELADO: PedidoCancelado
  CONFIRMADO --> [*]
  CANCELADO --> [*]
```

## Diagrama de secuencia: camino con compensación («no hay vehículo disponible»)

```mermaid
sequenceDiagram
  autonumber
  participant C as Cliente
  participant P as pedidos
  participant O as orquestador
  participant F as facturacion
  participant R as rastreo
  participant N as notificaciones
  C->>P: POST /pedidos
  P->>P: TX: pedido PENDIENTE + outbox (T1)
  P-->>O: PedidoCreado
  O-->>F: ReservarCredito (T2)
  F-->>O: CreditoReservado (factura EMITIDA)
  O-->>R: AsignarVehiculo (T3)
  R-->>O: VehiculoNoDisponible ✗
  O-->>F: LiberarCredito (C2)
  F-->>O: CreditoLiberado (factura ANULADA)
  O-->>P: CancelarPedido (C1)
  P-->>O: PedidoCancelado
  P-->>N: PedidoCancelado
  N->>N: aviso al cliente
  Note over O: saga = CANCELADO (estado final)
```

Las compensaciones se ejecutan en orden inverso (C2 y luego C1) y son idempotentes.
