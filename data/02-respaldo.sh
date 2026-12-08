#!/bin/bash
set -e
source "$(dirname "$0")/comun.sh"
P=$(primario)
echo "Primario actual: $P"
docker exec -u postgres "$P" bash -c 'source /etc/pgbackrest-secretos.env && pgbackrest --stanza=logiandes stanza-create && pgbackrest --stanza=logiandes check'
docker exec -u postgres "$P" bash -c 'source /etc/pgbackrest-secretos.env && pgbackrest --stanza=logiandes --type=full backup'
docker exec -u postgres "$P" bash -c 'source /etc/pgbackrest-secretos.env && pgbackrest --stanza=logiandes --type=diff backup'
docker exec -u postgres "$P" bash -c 'source /etc/pgbackrest-secretos.env && pgbackrest --stanza=logiandes info' | tee "$EVID/pgbackrest-info.txt"
docker exec "$P" cat /etc/cron.d/pgbackrest | tee "$EVID/cron-respaldo-diferencial.txt"
docker exec -u postgres "$P" psql -tAc "SELECT 'archivados=' || archived_count || ' fallidos=' || failed_count || ' ultimo=' || coalesce(last_archived_wal,'-') FROM pg_stat_archiver" | tee "$EVID/pg-stat-archiver.txt"
