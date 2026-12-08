#!/bin/bash
set -e
D=/var/lib/postgresql/data/pgdata
if [ -z "$PITR_OBJETIVO" ]; then
  echo "Falta PITR_OBJETIVO"
  exit 1
fi
rm -rf "$D"
mkdir -p "$D" /var/run/postgresql
chown -R postgres:postgres /var/lib/postgresql/data /var/run/postgresql
chmod 700 "$D"
echo "[$(date -u +%H:%M:%S)] Restaurando hasta: $PITR_OBJETIVO"
gosu postgres pgbackrest --stanza=logiandes --pg1-path="$D" --type=time --target="$PITR_OBJETIVO" --target-action=promote restore
echo "[$(date -u +%H:%M:%S)] Restauracion de archivos terminada, aplicando WAL"
gosu postgres pg_ctl -D "$D" -w -t 900 -l /tmp/pg.log -o "-c archive_mode=off -c synchronous_standby_names='' -c listen_addresses=''" start
until [ "$(gosu postgres psql -tAc 'SELECT pg_is_in_recovery()')" = "f" ]; do
  sleep 1
done
echo "[$(date -u +%H:%M:%S)] Base restaurada y promovida"
gosu postgres psql -d logiandes -c "SELECT count(*) AS pedidos_restaurados, max(creado) AS ultimo_pedido FROM pedidos" | tee /evidencias/pitr-consulta-control.txt
grep -iE "recovery stopping|starting point-in-time|archive recovery complete|selected new timeline" /tmp/pg.log | tee /evidencias/pitr-log-postgres.txt || true
gosu postgres psql -d logiandes -tAc "SELECT count(*) FROM pedidos" > /evidencias/pitr-conteo.txt
gosu postgres pg_ctl -D "$D" -m fast stop
