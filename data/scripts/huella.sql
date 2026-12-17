-- Filas y huella (MD5 de las columnas que nunca cambian) de lo creado hasta :corte
SELECT 'pedidos', count(*), md5(coalesce(string_agg(pedido_id::text || cliente || valor, ',' ORDER BY pedido_id), '')) FROM pedidos.pedidos WHERE creado_en <= :'corte'
UNION ALL
SELECT 'facturas', count(*), md5(coalesce(string_agg(factura_id::text || pedido_id || valor, ',' ORDER BY factura_id), '')) FROM facturacion.facturas WHERE creada_en <= :'corte'
UNION ALL
SELECT 'notificaciones', count(*), md5(coalesce(string_agg(id::text || pedido_id || tipo, ',' ORDER BY id), '')) FROM notificaciones.notificaciones WHERE enviada_en <= :'corte'
ORDER BY 1;
