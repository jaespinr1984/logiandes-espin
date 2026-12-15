-- Tabla 1 · Verificación de la prueba de no pérdida de mensajes.
-- Ejecutar DESPUÉS de que termine la carga y se vacíen las colas (ver pruebas/verificar.sh).
-- Los mensajes en DLQ se consultan aparte con rabbitmqctl (lo hace verificar.sh).

WITH
n AS (SELECT count(*) AS n FROM pedidos.pedidos),
m AS (
  SELECT
    (SELECT count(*) FROM pedidos.outbox WHERE tipo = 'PedidoCreado' AND enviado_en IS NOT NULL) AS creados_publicados,
    (SELECT count(*) FROM pedidos.outbox WHERE enviado_en IS NULL)
      + (SELECT count(*) FROM orquestador.outbox WHERE enviado_en IS NULL)
      + (SELECT count(*) FROM facturacion.outbox WHERE enviado_en IS NULL)
      + (SELECT count(*) FROM rastreo.outbox WHERE enviado_en IS NULL)                     AS outbox_pendiente,
    (SELECT count(*) FROM facturacion.mensajes_procesados WHERE tipo = 'ReservarCredito')   AS fact_procesados,
    (SELECT count(*) FROM facturacion.facturas)                                             AS facturas,
    (SELECT count(*) FROM rastreo.mensajes_procesados WHERE tipo = 'AsignarVehiculo')       AS rastreo_procesados,
    (SELECT count(*) FROM notificaciones.notificaciones)                                    AS notificaciones,
    (SELECT count(*) FROM (SELECT pedido_id FROM facturacion.facturas GROUP BY pedido_id HAVING count(*) > 1) x)          AS fact_dup,
    (SELECT count(*) FROM (SELECT pedido_id FROM rastreo.asignaciones GROUP BY pedido_id HAVING count(*) > 1) x)          AS asig_dup,
    (SELECT count(*) FROM (SELECT pedido_id FROM notificaciones.notificaciones GROUP BY pedido_id HAVING count(*) > 1) x) AS notif_dup,
    (SELECT count(*) FROM orquestador.sagas WHERE estado NOT IN ('CONFIRMADO', 'CANCELADO'))  AS saga_no_final,
    (SELECT count(*) FROM orquestador.sagas WHERE estado = 'CONFIRMADO')                      AS saga_conf,
    (SELECT count(*) FROM orquestador.sagas WHERE estado = 'CANCELADO')                       AS saga_canc,
    (SELECT count(*) FROM pedidos.pedidos WHERE estado = 'CONFIRMADO')                        AS ped_conf,
    (SELECT count(*) FROM pedidos.pedidos WHERE estado = 'CANCELADO')                         AS ped_canc,
    (SELECT count(*) FROM orquestador.saga_historial WHERE evento = 'VehiculoNoDisponible')   AS sin_vehiculo,
    (SELECT count(*) FROM facturacion.facturas WHERE estado = 'ANULADA')                      AS anuladas,
    (SELECT count(*) FROM facturacion.facturas f JOIN pedidos.pedidos p USING (pedido_id)
       WHERE p.estado = 'CANCELADO' AND f.estado = 'EMITIDA')                                 AS comp_faltante,
    (SELECT count(*) FROM pedidos.pedidos p JOIN orquestador.sagas s ON s.saga_id = p.pedido_id
       WHERE p.estado <> s.estado)                                                            AS incoherentes,
    (SELECT count(*) FROM pedidos.duplicados_descartados) + (SELECT count(*) FROM orquestador.duplicados_descartados)
      + (SELECT count(*) FROM facturacion.duplicados_descartados) + (SELECT count(*) FROM rastreo.duplicados_descartados)
      + (SELECT count(*) FROM notificaciones.duplicados_descartados)                          AS dup_descartados
)
SELECT metrica, esperado, medido,
       CASE WHEN esperado IS NULL THEN 'info'
            WHEN esperado = medido THEN 'OK'
            ELSE 'REVISAR' END AS resultado
FROM n, m, LATERAL (VALUES
  ( 1, 'Pedidos registrados (N)',                              n.n,             n.n),
  ( 2, 'Eventos PedidoCreado publicados desde el outbox',      n.n,             m.creados_publicados),
  ( 3, 'Mensajes pendientes en los outbox',                    0,               m.outbox_pendiente),
  ( 4, 'Facturación: ReservarCredito procesados (N - DLQ)',    n.n,             m.fact_procesados),
  ( 5, 'Rastreo: AsignarVehiculo procesados (= facturas)',     m.facturas,      m.rastreo_procesados),
  ( 6, 'Notificaciones enviadas (una por pedido)',             n.n,             m.notificaciones),
  ( 7, 'Facturas duplicadas',                                  0,               m.fact_dup),
  ( 8, 'Asignaciones de vehículo duplicadas',                  0,               m.asig_dup),
  ( 9, 'Notificaciones duplicadas',                            0,               m.notif_dup),
  (10, 'SAGA en estado no final',                              0,               m.saga_no_final),
  (11, 'SAGA CONFIRMADO (= pedidos CONFIRMADO)',               m.ped_conf,      m.saga_conf),
  (12, 'SAGA CANCELADO (= pedidos CANCELADO)',                 m.ped_canc,      m.saga_canc),
  (13, 'Compensación C2: facturas ANULADAS (= sin vehículo)',  m.sin_vehiculo,  m.anuladas),
  (14, 'Pedidos cancelados con factura aún EMITIDA',           0,               m.comp_faltante),
  (15, 'Pedidos con estado distinto al de su SAGA',            0,               m.incoherentes),
  (16, 'Duplicados recibidos y descartados (idempotencia)',    NULL,            m.dup_descartados)
) AS t(orden, metrica, esperado, medido)
ORDER BY orden;

-- Detalle: motivos de cancelación
SELECT motivo, count(*) AS pedidos
FROM pedidos.pedidos WHERE estado = 'CANCELADO'
GROUP BY motivo ORDER BY pedidos DESC LIMIT 10;

-- Detalle: duplicados descartados por servicio
SELECT 'pedidos' AS servicio, count(*) FROM pedidos.duplicados_descartados
UNION ALL SELECT 'orquestador', count(*) FROM orquestador.duplicados_descartados
UNION ALL SELECT 'facturacion', count(*) FROM facturacion.duplicados_descartados
UNION ALL SELECT 'rastreo', count(*) FROM rastreo.duplicados_descartados
UNION ALL SELECT 'notificaciones', count(*) FROM notificaciones.duplicados_descartados;
