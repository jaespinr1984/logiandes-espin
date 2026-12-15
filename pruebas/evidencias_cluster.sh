#!/usr/bin/env bash
# Evidencias del Paso 1 para el informe: clúster de 3 nodos, colas de quórum, TLS y usuarios.
# Uso: ./pruebas/evidencias_cluster.sh > pruebas/resultados/evidencias-cluster.txt
cd "$(dirname "$0")/.."
R="docker compose exec -T rabbitmq1"

echo "### 1. Estado del clúster (3 nodos)";            $R rabbitmqctl cluster_status
echo; echo "### 2. Colas y su tipo (quorum)";          $R rabbitmqctl list_queues -p logiandes name type
echo; echo "### 3. Réplicas de una cola de quórum";    $R rabbitmq-queues quorum_status q.facturacion --vhost logiandes --formatter table
echo; echo "### 4. Listeners (5671 = AMQP sobre TLS)"; $R rabbitmq-diagnostics listeners
echo; echo "### 5. Usuarios";                          $R rabbitmqctl list_users
echo; echo "### 6. Permisos por usuario en el vhost";  $R rabbitmqctl list_permissions -p logiandes
echo; echo "### 7. Políticas";                         $R rabbitmqctl list_policies -p logiandes
echo; echo "### 8. Conexiones de los servicios (TLS)"; $R rabbitmqctl list_connections user peer_host ssl ssl_protocol
