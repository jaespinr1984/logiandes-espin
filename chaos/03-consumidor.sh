#!/usr/bin/env bash
# Experimento 3: facturación se detiene por completo durante 3 minutos.
# Hipótesis: el cliente no lo nota (la API sigue respondiendo 201), los mensajes esperan en la cola y, al volver, se emite
# exactamente una factura por cada entrega confirmada.
set -euo pipefail
. "$(dirname "$0")/comun.sh"
empezar 3-consumidor 6m
trap '$K annotate scaledobject facturacion autoscaling.keda.sh/paused-replicas- autoscaling.keda.sh/paused- >/dev/null 2>&1 || true' EXIT
marca fallo "Facturación a 0 réplicas (KEDA en pausa)"
$K annotate scaledobject facturacion autoscaling.keda.sh/paused-replicas="0" --overwrite
$K delete pods -l app=facturacion --grace-period=0 --force --wait=false 2>/dev/null || true
for _ in 1 2 3 4 5 6; do sleep 30; echo "$(date +%H:%M:%S) réplicas=$(replicas facturacion) q.facturacion=$(prom_valor 'max(rabbitmq_detailed_queue_messages%7Bqueue%3D%22q.facturacion%22%7D)')"; done | tee "$D/cola.txt"
marca restaurado "Se reactiva facturación"
$K annotate scaledobject facturacion autoscaling.keda.sh/paused-replicas-
terminar
