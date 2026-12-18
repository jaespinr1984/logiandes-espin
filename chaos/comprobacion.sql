SELECT 'confirmados_al_cliente', count(*) FROM ack
UNION ALL SELECT 'perdidos', count(*) FROM ack WHERE NOT EXISTS (SELECT 1 FROM pedidos.pedidos p WHERE p.pedido_id = ack.pedido_id)
UNION ALL SELECT 'saga_sin_terminar', count(*) FROM ack JOIN pedidos.pedidos USING (pedido_id) WHERE estado = 'PENDIENTE'
UNION ALL SELECT 'entregas_confirmadas', count(*) FROM ack JOIN pedidos.pedidos USING (pedido_id) WHERE estado = 'CONFIRMADO'
UNION ALL SELECT 'facturas_emitidas', count(*) FROM ack JOIN facturacion.facturas USING (pedido_id) WHERE estado = 'EMITIDA'
UNION ALL SELECT 'pedidos_con_factura_duplicada', count(*) FROM (SELECT pedido_id FROM ack JOIN facturacion.facturas USING (pedido_id) GROUP BY 1 HAVING count(*) > 1) d
UNION ALL SELECT 'confirmados_sin_aviso', count(*) FROM ack JOIN pedidos.pedidos p USING (pedido_id) WHERE p.estado <> 'PENDIENTE' AND NOT EXISTS (SELECT 1 FROM notificaciones.notificaciones n WHERE n.pedido_id = p.pedido_id);
