#!/usr/bin/env bash
# Muestra la Tabla 1 (verificación) + el estado de las colas y DLQ en RabbitMQ.
# Uso: ./pruebas/verificar.sh
set -uo pipefail
cd "$(dirname "$0")/.."

echo "================ Colas en RabbitMQ (mensajes listos / sin ack) ================"
docker compose exec -T rabbitmq1 rabbitmqctl list_queues -p logiandes \
  name type messages_ready messages_unacknowledged

echo ""
echo "================ Mensajes en DLQ ================"
docker compose exec -T rabbitmq1 rabbitmqctl list_queues -p logiandes name messages --no-table-headers \
  | grep "\.dlq" || true

echo ""
echo "================ Tabla 1: verificación en PostgreSQL ================"
docker compose exec -T postgres psql -U logiandes -d logiandes -f - < pruebas/verificacion.sql
