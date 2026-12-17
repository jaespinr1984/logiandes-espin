#!/bin/bash
# Integridad, doble cifrado y retención de los respaldos en MinIO (la restauración verificada está en data/05-pitr.sh)
set -e
source "$(dirname "$0")/comun.sh"
SALIDA="$EVID/05-respaldos.txt"

primario() {
  for n in pg-1 pg-2 pg-3; do
    if docker exec "$n" true > /dev/null 2>&1; then
      docker exec "$n" patronictl -c /etc/patroni/patroni.yml list -f tsv | awk -F'\t' '$4=="Leader" {print $2}'
      return
    fi
  done
}

pgbr() {
  docker exec -u postgres "$(primario)" bash -c "source /etc/pgbackrest-secretos.env && pgbackrest --stanza=logiandes $*"
}

{
  titulo "1. Integridad del repositorio (pgbackrest verify)"
  pgbr --log-level-console=detail verify

  titulo "2. Los archivos están cifrados dos veces (pgBackRest y SSE-KMS)"
  ARCHIVO=$(mcx ls --recursive logiandes/pg-backups/ | awk '{print $NF}' | grep "backup.manifest$" | head -1)
  echo "Objeto: pg-backups/$ARCHIVO"
  mcx stat "logiandes/pg-backups/$ARCHIVO" | grep -E "Name|Encryption" | head -2
  echo -n "Primeros bytes del objeto: "
  mcx cat "logiandes/pg-backups/$ARCHIVO" | head -c 8; echo

  titulo "3. Retención: la cuenta pgbackrest NO puede borrar; expira la cuenta pgbackrest-expira"
  pgbr --type=full backup > /dev/null
  echo "Respaldos completos: $(pgbr --output=json info | grep -o '"type":"full"' | wc -l)"
  pgbr --repo1-retention-full=1 expire 2>&1 | grep -E "AccessDenied|ERROR" | head -2 || true
  echo "Tras el intento con la cuenta pgbackrest: $(pgbr --output=json info | grep -o '"type":"full"' | wc -l)"
  docker exec -u postgres "$(primario)" bash -c "source /etc/pgbackrest-secretos.env && PGBACKREST_REPO1_S3_KEY=pgbackrest-expira PGBACKREST_REPO1_S3_KEY_SECRET='$PGBACKREST_EXPIRA_S3_SECRET' pgbackrest --stanza=logiandes --repo1-retention-full=1 expire" 2>&1 | grep -E "expire full|remove|command end" || true
  pgbr info
} 2>&1 | tee "$SALIDA"
