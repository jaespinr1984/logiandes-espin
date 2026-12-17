#!/usr/bin/env bash
# Paso 1: construye la imagen t7 y despliega los servicios con requests, limits y tres sondas.
# Uso: ./scaling/scripts/02-servicios.sh
set -euo pipefail
. "$(dirname "$0")/comun.sh"
paso "1/3 Imagen logiandes/servicios:t7c"
docker build -t logiandes/servicios:t7c "$RAIZ/services"
paso "2/3 Políticas de la malla y PostgreSQL (max_connections=300)"
kubectl apply -f "$RAIZ/k8s/base/60-politicas-malla.yaml" >/dev/null
kubectl apply -f "$RAIZ/k8s/base/10-postgres.yaml" >/dev/null
$K rollout status statefulset/postgres --timeout=300s
echo "CREATE INDEX IF NOT EXISTS facturas_pedido ON facturacion.facturas (pedido_id);" \
  | $K exec -i postgres-0 -c postgres -- psql -U logiandes -d logiandes
paso "RabbitMQ (reinicio nodo a nodo solo si cambió: 2-4 min)"
kubectl apply -f "$RAIZ/k8s/base/20-rabbitmq.yaml" >/dev/null
$K rollout status statefulset/rabbitmq --timeout=900s
paso "3/3 Servicios y borde"
kubectl apply -f "$RAIZ/k8s/base/30-servicios.yaml" -f "$RAIZ/k8s/base/50-gateway.yaml" >/dev/null
for s in pedidos orquestador facturacion rastreo notificaciones gateway; do $K rollout status deployment/$s --timeout=300s; done
esperar_borde
$K get pods
ok "Servicios desplegados"
