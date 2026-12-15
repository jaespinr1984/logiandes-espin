# Topología de mensajería (exchanges, colas, bindings, DLX)

Se ve en GitHub directamente (Mermaid). Para el informe: captura de pantalla o https://mermaid.live

```mermaid
flowchart LR
  subgraph Productores
    P[pedidos<br/>outbox + relevo]
    O[orquestador<br/>outbox + relevo]
    F[facturacion]
    R[rastreo]
  end

  EV{{logiandes.eventos<br/>topic}}
  CMD{{logiandes.comandos<br/>topic}}
  RET{{logiandes.reintentos<br/>direct}}
  DLX{{logiandes.dlx<br/>direct}}

  P -- pedido.creado / confirmado / cancelado --> EV
  F -- credito.* --> EV
  R -- vehiculo.* --> EV
  O -- comandos --> CMD

  EV -- "pedido.#, credito.#, vehiculo.#" --> QO[(q.orquestador<br/>quorum)]
  EV -- "pedido.confirmado, pedido.cancelado" --> QN[(q.notificaciones<br/>quorum)]
  CMD -- "facturacion.*" --> QF[(q.facturacion<br/>quorum)]
  CMD -- "rastreo.*" --> QR[(q.rastreo<br/>quorum)]
  CMD -- "pedidos.*" --> QP[(q.pedidos<br/>quorum)]

  QF -. error transitorio .-> RET
  RET -- "facturacion.5s / .30s / .2m" --> QFR[(q.facturacion.reintento.5s / 30s / 2m<br/>TTL)]
  QFR -. TTL vencido .-> QF

  QF -. "reject o delivery-limit=5" .-> DLX
  DLX -- facturacion --> DLQF[(q.facturacion.dlq)]
```

La misma estructura (cola de negocio + 3 colas de reintento + DLQ) existe para los 5 dominios:
`pedidos`, `orquestador`, `facturacion`, `rastreo`, `notificaciones` (25 colas en total, todas de quórum).
La definición completa está en `messaging/definiciones.json` (generada por `messaging/generar_definiciones.py`).
