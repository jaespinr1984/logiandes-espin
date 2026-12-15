#!/usr/bin/env bash
# Paso 3: envía un mensaje mal formado (no es JSON) a facturación.
# Facturación debe rechazarlo -> DLX -> q.facturacion.dlq -> alerta MensajesEnDLQ en Prometheus.
cd "$(dirname "$0")/.."

echo "1) Publicando mensaje mal formado en logiandes.comandos ..."
curl -s -u admin:admin -H "content-type: application/json" -X POST \
  -d '{"properties":{"message_id":"prueba-dlq-1","type":"ReservarCredito"},"routing_key":"facturacion.reservar_credito","payload":"esto no es json","payload_encoding":"string"}' \
  http://localhost:15672/api/exchanges/logiandes/logiandes.comandos/publish
echo ""
sleep 3

echo ""
echo "2) Log de facturación:"
docker compose logs --tail 2 facturacion

echo ""
echo "3) Mensajes en las DLQ:"
docker compose exec -T rabbitmq1 rabbitmqctl list_queues -p logiandes name messages | grep dlq

echo ""
echo "4) Espera ~40 s y abre http://localhost:9090/alerts -> MensajesEnDLQ debe estar en Firing (rojo)."
