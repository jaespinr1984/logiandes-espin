# ADR-0004: Usar replicación síncrona por quórum (ANY 1) en la base transaccional

**Estado:** Aceptado · **Fecha:** 2026-12-07

## Contexto

- Objetivo de la Tarea 1 (Tabla 2b) para la BD transaccional ante la falla de un nodo o zona: **RTO ≤ 5 min y RPO = 0**. Latencia de la API: **p95 < 400 ms**.
- Pedidos y comprobantes del SRI no se pueden reconstruir: una escritura confirmada al cliente y luego perdida es dinero o un riesgo tributario.
- En la Tarea 3 se midió el clúster Patroni (1 primario + 2 réplicas) con `kill -9` del primario bajo una carga de 50 escrituras/s (ver informe, Tabla 1).
- En el laboratorio 5 (semana 2) la réplica asíncrona con retraso perdió **204 pedidos confirmados (RPO observado 48 s)**.

## Alternativas consideradas

1. **Asíncrona** (`synchronous_mode: false`).
   - Ventajas: menor latencia de escritura; el primario no depende de ninguna réplica.
   - Desventajas: el RPO depende del retraso de la réplica en el momento de la caída; no garantiza RPO = 0.
2. **Síncrona por quórum ANY 1** (`synchronous_mode: quorum`, `synchronous_node_count: 1`).
   - Ventajas: cada `COMMIT` confirmado ya está en al menos una réplica, y Patroni solo promueve una réplica del quórum. RPO = 0.
   - Desventajas: suma a cada escritura el tiempo de ida y vuelta hasta la réplica más rápida (entre zonas de AWS, ~1–2 ms).
3. **Síncrona con un nodo fijo** (`synchronous_mode: on`).
   - Ventajas: RPO = 0.
   - Desventajas: si esa réplica se cae o se pone lenta, se frenan todas las escrituras; con quórum basta cualquiera de las dos.
4. **Mixta por tipo de transacción** (`synchronous_commit` por sesión).
   - Ventajas: se paga la latencia solo donde importa.
   - Desventajas: hay que clasificar bien cada transacción en el código.

## Decisión

Adoptaremos **replicación síncrona por quórum ANY 1** como valor por defecto del clúster, combinada por tipo de transacción:

- Pedidos, facturación y *outbox* del SRI: `synchronous_commit = on` (valor por defecto) → RPO 0.
- Historial de posiciones de rastreo: `SET LOCAL synchronous_commit = local` en esas transacciones, porque la app reenvía su buffer y una posición perdida no tiene impacto de negocio.

## Consecuencias

- (+) Se cumple el RPO = 0 de la Tarea 1 sin depender de una réplica en particular.
- (+) El costo medido en latencia es pequeño frente al presupuesto de 400 ms del p95 de la API.
- (−) Si caen las dos réplicas a la vez, las escrituras se detienen hasta que vuelva una. Se acepta: es preferible a perder pedidos; Patroni alerta y el operador puede pasar a asíncrono de forma temporal y consciente.
- (−) El RTO (~30 s) lo fija sobre todo el `ttl` de Patroni (30 s), no el modo de replicación.

## Cumplimiento

- `patronictl list` debe mostrar dos *Quorum Standby* y `SHOW synchronous_standby_names` = `ANY 1 (...)`.
- Repetir `data/04-failover.sh sincrono` antes de cada entrega y en el Proyecto Final: 0 escrituras confirmadas perdidas.
- Alarma (Tarea 4) si alguna réplica queda fuera del quórum más de 5 min.
