#!/usr/bin/env bash
# Diagnóstico de rendimiento: qué está haciendo PostgreSQL y cuánto CPU usa cada contenedor.
# Uso: ./pruebas/diagnostico_bd.sh   (guarda todo en pruebas/resultados/diagnostico-bd.txt)
cd "$(dirname "$0")/.."
OUT=pruebas/resultados/diagnostico-bd.txt
PSQL="docker compose exec -T postgres psql -U logiandes -d logiandes"
{
  echo "### $(date '+%H:%M:%S') Mensajes pendientes en q.orquestador"
  docker compose exec -T rabbitmq1 rabbitmqctl list_queues -p logiandes name messages_ready | grep "^q.orquestador[[:space:]]"

  echo; echo "### CPU por contenedor (antes del VACUUM)"
  docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}"

  echo; echo "### Consultas activas en PostgreSQL"
  $PSQL -c "SELECT left(regexp_replace(query, '\s+', ' ', 'g'), 90) AS consulta, count(*) FROM pg_stat_activity WHERE state='active' AND pid <> pg_backend_pid() GROUP BY 1 ORDER BY 2 DESC;"

  echo; echo "### Filas vivas y muertas en los outbox"
  $PSQL -c "SELECT schemaname, relname, n_live_tup AS vivas, n_dead_tup AS muertas, last_autovacuum FROM pg_stat_user_tables WHERE relname = 'outbox' ORDER BY n_dead_tup DESC;"

  echo; echo "### VACUUM ANALYZE de los outbox"
  $PSQL -c "VACUUM ANALYZE pedidos.outbox, orquestador.outbox, facturacion.outbox, rastreo.outbox;"

  sleep 15
  echo; echo "### $(date '+%H:%M:%S') CPU por contenedor (15 s después del VACUUM)"
  docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}"

  echo; echo "### $(date '+%H:%M:%S') Mensajes pendientes en q.orquestador"
  docker compose exec -T rabbitmq1 rabbitmqctl list_queues -p logiandes name messages_ready | grep "^q.orquestador[[:space:]]"
} > "$OUT" 2>&1
echo "Listo. Diagnóstico guardado en $OUT"
