#!/usr/bin/env bash
# Qué limita a PostgreSQL bajo carga (solo lectura). Ejecutar en OTRA terminal durante una prueba.
# Uso: ./scaling/scripts/diagnostico-bd.sh
set -uo pipefail
. "$(dirname "$0")/comun.sh"
OUT="$RESULTADOS/diagnostico-bd.txt"
cat > "$SECRETOS/diag.sql" <<'SQL'
\timing off
\echo ### Configuración
SELECT name, setting, unit FROM pg_settings WHERE name IN ('fsync','synchronous_commit','shared_buffers','wal_buffers','max_wal_size','autovacuum_naptime','commit_delay','max_connections','jit');
\echo ### Conexiones por estado
SELECT state, count(*) FROM pg_stat_activity WHERE datname='logiandes' GROUP BY 1 ORDER BY 2 DESC;
\echo ### Muestras de actividad (40 cada 0,25 s)
CREATE TEMP TABLE m(ev text, q text);
SELECT pg_stat_reset_shared('wal');
DO $$ BEGIN FOR i IN 1..40 LOOP
  PERFORM pg_stat_clear_snapshot();
  INSERT INTO m SELECT coalesce(wait_event_type||':'||wait_event,'CPU'), left(regexp_replace(query,'\s+',' ','g'),85)
    FROM pg_stat_activity WHERE state='active' AND pid<>pg_backend_pid() AND datname='logiandes';
  PERFORM pg_sleep(0.25); END LOOP; END $$;
SELECT ev AS espera, q AS consulta, count(*) FROM m GROUP BY 1,2 ORDER BY 3 DESC LIMIT 20;
\echo ### WAL en esos 10 s
SELECT wal_records, wal_fpi, pg_size_pretty(wal_bytes) AS bytes, wal_write, wal_sync FROM pg_stat_wal;
\echo ### Transacciones en 5 s
SELECT xact_commit AS antes FROM pg_stat_database WHERE datname='logiandes' \gset
SELECT pg_sleep(5);
SELECT (xact_commit - :antes)/5 AS transacciones_por_segundo FROM pg_stat_database WHERE datname='logiandes';
\echo ### Tablas
SELECT schemaname||'.'||relname AS tabla, n_live_tup vivas, n_dead_tup muertas, seq_scan, seq_tup_read, idx_scan, n_tup_hot_upd hot, last_autovacuum, last_autoanalyze FROM pg_stat_user_tables ORDER BY seq_tup_read DESC LIMIT 12;
\echo ### Índices de los outbox
SELECT schemaname, indexrelname, idx_scan, idx_tup_read, pg_size_pretty(pg_relation_size(indexrelid)) FROM pg_stat_user_indexes WHERE relname='outbox' ORDER BY idx_tup_read DESC;
\echo ### Plan de la consulta del relevo
EXPLAIN (ANALYZE, BUFFERS) SELECT id, message_id, exchange, routing_key, tipo, cuerpo FROM pedidos.outbox WHERE enviado_en IS NULL ORDER BY id LIMIT 25;
EXPLAIN (ANALYZE, BUFFERS) SELECT id, message_id, exchange, routing_key, tipo, cuerpo FROM orquestador.outbox WHERE enviado_en IS NULL ORDER BY id LIMIT 25;
SQL
{
  echo "### $(date)"
  $K exec -i postgres-0 -c postgres -- psql -U logiandes -d logiandes -P pager=off < "$SECRETOS/diag.sql"
  echo "### Velocidad de fsync del disco"
  $K exec postgres-0 -c postgres -- sh -c 'pg_test_fsync -s 1 -f /var/lib/postgresql/data/prueba-fsync 2>&1 | head -12; rm -f /var/lib/postgresql/data/prueba-fsync; uptime'
  echo "### CPU"; kubectl top pods -n "$NS" --sum | head -30; kubectl top nodes
} > "$OUT" 2>&1
ok "Diagnóstico en load/resultados/diagnostico-bd.txt"
