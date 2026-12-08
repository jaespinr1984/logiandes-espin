#!/bin/bash
set -e
D=/var/lib/postgresql/data/pgdata
mkdir -p /evidencias/tarea4
rm -rf "$D"
mkdir -p "$D" /var/run/postgresql
chown -R postgres:postgres /var/lib/postgresql/data /var/run/postgresql
chmod 700 "$D"
echo "[$(date -u +%H:%M:%S)] Restaurando el ultimo respaldo desde repo2 (MinIO distribuido, bucket pg-backups)"
gosu postgres pgbackrest --stanza=logiandes --repo=2 --pg1-path="$D" --type=immediate --target-action=promote restore
gosu postgres pg_ctl -D "$D" -w -t 900 -l /tmp/pg.log -o "-c archive_mode=off -c synchronous_standby_names='' -c listen_addresses=''" start
until [ "$(gosu postgres psql -tAc 'SELECT pg_is_in_recovery()')" = "f" ]; do
  sleep 1
done
echo "[$(date -u +%H:%M:%S)] Base restaurada y promovida"
gosu postgres psql -d logiandes -c "SELECT count(*) AS pedidos_restaurados, max(id) AS ultimo_id FROM pedidos"
gosu postgres psql -d logiandes -tAc "SELECT count(*) || ' ' || coalesce(max(id), 0) FROM pedidos" > /evidencias/tarea4/05-restauracion-conteo.txt
gosu postgres pg_ctl -D "$D" -m fast stop > /dev/null
