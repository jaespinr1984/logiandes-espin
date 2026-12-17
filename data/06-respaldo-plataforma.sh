#!/bin/bash
# Crea la stanza y un respaldo completo de los datos reales en MinIO distribuido. Uso: ./06-respaldo-plataforma.sh
set -e
source "$(dirname "$0")/comun.sh"
pgbr() { docker exec -u postgres "$(primario)" bash -c "source /etc/pgbackrest-secretos.env && pgbackrest --stanza=logiandes $*"; }
pgbr stanza-create
pgbr check
pgbr --type=full backup
pgbr info | tee "$EVID/pgbackrest-info.txt"
