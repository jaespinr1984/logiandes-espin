#!/usr/bin/env bash
# Radiografía del flujo de un pedido: Pods, RabbitMQ, KEDA, outbox y últimos registros. Solo lectura.   Uso: make estado
set -uo pipefail
. "$(dirname "$0")/comun.sh"
exec > >(tee "$SECRETOS/estado.txt") 2>&1
date; kubectl get nodes
echo "## Pods"; kubectl get pods -A -o wide | grep -vE 'kube-system|local-path'
echo "## Consumidores"; $K get deploy,hpa,scaledobject
echo "## RabbitMQ"
for i in 0 1 2; do echo "-- rabbitmq-$i"; timeout 40 $K exec rabbitmq-$i -c rabbitmq -- rabbitmqctl -q cluster_status 2>&1 | grep -iE -A6 'Running Nodes|Partitions|Alarms|error' | head -30; done
timeout 60 $K exec rabbitmq-0 -c rabbitmq -- rabbitmqctl -q list_queues -p logiandes name messages consumers state 2>&1 | head -40
timeout 60 $K exec rabbitmq-0 -c rabbitmq -- rabbitmqctl -q list_connections user state 2>&1 | sort | uniq -c | head
for i in 0 1 2; do echo "-- registro rabbitmq-$i"; $K logs rabbitmq-$i -c rabbitmq --tail=200 | grep -iE 'error|warn|partition|elect|timeout|down' | tail -6 | cut -c1-260; done
echo "## Mensajes sin publicar (outbox)"
sql_bd -F ' | ' -c "SELECT 'pedidos', count(*) FROM pedidos.outbox WHERE enviado_en IS NULL UNION ALL SELECT 'orquestador', count(*) FROM orquestador.outbox WHERE enviado_en IS NULL UNION ALL SELECT 'facturacion', count(*) FROM facturacion.outbox WHERE enviado_en IS NULL UNION ALL SELECT 'rastreo', count(*) FROM rastreo.outbox WHERE enviado_en IS NULL" < /dev/null
sql_bd -F ' | ' -c "SELECT estado, count(*), max(creado_en) FROM pedidos.pedidos GROUP BY 1" < /dev/null
echo "## Registros"
for d in pedidos orquestador facturacion rastreo notificaciones; do echo "-- $d"; $K logs -l app=$d -c $d --tail=12 --prefix 2>&1 | cut -c1-330 | tail -14; done
echo "-- proxy del orquestador"; $K logs -l app=orquestador -c linkerd-proxy --tail=15 2>&1 | cut -c1-260
echo "-- KEDA"; kubectl -n keda logs deploy/keda-operator --tail=12 2>&1 | cut -c1-300
echo "-- Linkerd"; kubectl -n linkerd get pods -o wide; linkerd check 2>&1 | grep -vE '^√|^$' | head -15
echo "## Avisos recientes"; kubectl get events -A --sort-by=.lastTimestamp | grep -v Normal | tail -20 | cut -c1-240
echo "FIN-ESTADO $(date)"
