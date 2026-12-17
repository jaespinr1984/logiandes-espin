#!/usr/bin/env bash
# Paso 1: construye la imagen t7 y despliega los servicios con requests, limits y tres sondas.
# Uso: ./scaling/scripts/02-servicios.sh
set -euo pipefail
. "$(dirname "$0")/comun.sh"
paso "1/3 Imagen logiandes/servicios:pf2"
docker build -t logiandes/servicios:pf2 "$RAIZ/services"
paso "2/3 Políticas de la malla"
kubectl apply -f "$RAIZ/k8s/base/60-politicas-malla.yaml" >/dev/null
paso "RabbitMQ (reinicio nodo a nodo solo si cambió: 2-4 min)"
kubectl apply -f "$RAIZ/k8s/base/20-rabbitmq.yaml" >/dev/null
$K rollout status statefulset/rabbitmq --timeout=900s
paso "3/3 Servicios y borde"
kubectl apply -f "$RAIZ/k8s/base/30-servicios.yaml" -f "$RAIZ/k8s/base/50-gateway.yaml" >/dev/null
for s in pedidos orquestador facturacion rastreo notificaciones gateway; do $K rollout status deployment/$s --timeout=300s; done
esperar_borde
$K get pods
ok "Servicios desplegados"
