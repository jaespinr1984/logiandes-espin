#!/bin/bash
# Se ejecuta en un contenedor aislado: restaura desde MinIO hasta un punto con nombre y calcula la huella de los datos.
set -e
D=/var/lib/postgresql/data/pgdata
: "${PUNTO:?falta PUNTO}" "${CORTE:?falta CORTE}"
rm -rf "$D"; mkdir -p "$D" /var/run/postgresql
chown -R postgres:postgres /var/lib/postgresql/data /var/run/postgresql; chmod 700 "$D"
echo "[$(date -u +%H:%M:%S)] Restaurando desde MinIO hasta el punto '$PUNTO'"
gosu postgres pgbackrest --stanza=logiandes --pg1-path="$D" --type=name --target="$PUNTO" --target-action=promote restore
echo "[$(date -u +%H:%M:%S)] Archivos restaurados; aplicando WAL"
# archive_mode=off: la copia restaurada nunca escribe en el repositorio del clúster real
gosu postgres pg_ctl -D "$D" -w -t 900 -l /tmp/pg.log -o "-c archive_mode=off -c synchronous_standby_names='' -c listen_addresses='' -c ssl=off" start
until [ "$(gosu postgres psql -tAc 'SELECT pg_is_in_recovery()')" = f ]; do sleep 1; done
echo "[$(date -u +%H:%M:%S)] Base restaurada y promovida"
grep -iE "recovery stopping|archive recovery complete|selected new timeline" /tmp/pg.log || true
gosu postgres psql -d logiandes -v ON_ERROR_STOP=1 -v corte="$CORTE" -tA -F ' ' -f /scripts/huella.sql | sed 's/^/HUELLA /'
gosu postgres pg_ctl -D "$D" -m fast stop > /dev/null
