#!/bin/bash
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

sql() {
  docker exec -u postgres "$(primario)" psql -d logiandes -tAc "$1"
}

if ! grep -q "^PGBACKREST_REPO2_S3_KEY=" ../data/.env; then
  echo "Agregando las credenciales de repo2 (cuenta pgbackrest) a data/.env"
  printf "\nPGBACKREST_REPO2_S3_KEY=pgbackrest\nPGBACKREST_REPO2_S3_KEY_SECRET=%s\nPGBACKREST_REPO2_CIPHER_PASS=%s\n" "$PGBACKREST_S3_SECRET" "$PGBACKREST_REPO2_CIPHER_PASS" >> ../data/.env
fi
docker cp cliente-s3:/root/.mc/certs/CAs/ca.crt ca-publica/ca.crt

{
  titulo "1. Recrear los nodos PostgreSQL con repo2 (MinIO distribuido) en pgbackrest.conf"
  (cd ../data && docker compose up -d pg-1 pg-2 pg-3 2>&1 | grep -E "Recreated|Started|Running" || true)
  echo "Esperando a Patroni..."
  for i in $(seq 1 60); do
    if [ "$(docker exec pg-1 patronictl -c /etc/patroni/patroni.yml list 2>/dev/null | grep -cE 'streaming|Leader')" = "3" ]; then break; fi
    sleep 5
  done
  docker exec pg-1 patronictl -c /etc/patroni/patroni.yml list
  grep -E "^repo2" ../data/pgbackrest/pgbackrest.conf

  titulo "2. Datos de control antes del respaldo"
  sql "INSERT INTO pedidos (cliente) SELECT 'cliente-tarea4-' || g FROM generate_series(1, 500) g" > /dev/null
  CONTROL=$(sql "SELECT count(*) || ' ' || coalesce(max(id), 0) FROM pedidos")
  echo "Pedidos y ultimo id en el primario: $CONTROL"

  titulo "3. Stanza en repo2 y respaldo completo"
  pgbr stanza-create
  pgbr check
  pgbr --repo=2 --type=full --no-expire-auto backup
  pgbr --repo=2 info

  titulo "4. Verificacion de integridad (pgbackrest verify)"
  pgbr --repo=2 --log-level-console=detail verify

  titulo "5. Los archivos del repositorio estan cifrados dos veces"
  ARCHIVO=$(mcx ls --recursive logiandes/pg-backups/logiandes/backup/logiandes/ | awk '{print $NF}' | grep "backup.manifest$" | head -1)
  echo "Objeto: pg-backups/logiandes/backup/logiandes/$ARCHIVO"
  mcx stat "logiandes/pg-backups/logiandes/backup/logiandes/$ARCHIVO" | grep -E "Name|Encryption" | head -2
  echo -n "Primeros bytes leidos por la cuenta de auditoria (cifrado de pgBackRest, 'Salted__'): "
  mcx cat "auditoria/pg-backups/logiandes/backup/logiandes/$ARCHIVO" | head -c 16 | od -An -c | head -1

  titulo "6. Restauracion de prueba desde repo2 en un contenedor aislado"
  (cd ../data && docker compose --profile pitr run --rm -T --entrypoint bash restauracion /scripts/restaurar-repo2.sh)
  RESTAURADO=$(tr -d '\r\n' < "$EVID/05-restauracion-conteo.txt")
  echo "Control en el primario: $CONTROL"
  echo "Restaurado desde repo2: $RESTAURADO"
  if [ "$CONTROL" = "$RESTAURADO" ]; then echo "Verificacion: OK, los datos coinciden"; else echo "Verificacion: NO coinciden"; fi

  titulo "7. Retencion: la cuenta pgbackrest NO puede borrar; la expiracion usa la cuenta pgbackrest-expira"
  pgbr --repo=2 --type=full --no-expire-auto backup > /dev/null
  echo "Respaldos completos en repo2 antes de expirar: $(pgbr --repo=2 --output=json info | grep -o '"type":"full"' | wc -l)"
  echo "Intento de expirar (retencion 1) con la cuenta pgbackrest:"
  pgbr --repo=2 --repo2-retention-full=1 expire 2>&1 | grep -E "AccessDenied|ERROR" | head -2 || true
  echo "Respaldos completos despues del intento: $(pgbr --repo=2 --output=json info | grep -o '"type":"full"' | wc -l) (no se borro nada)"
  echo "Expiracion con la cuenta pgbackrest-expira:"
  docker exec -u postgres "$(primario)" bash -c "source /etc/pgbackrest-secretos.env && PGBACKREST_REPO2_S3_KEY=pgbackrest-expira PGBACKREST_REPO2_S3_KEY_SECRET='$PGBACKREST_EXPIRA_S3_SECRET' pgbackrest --stanza=logiandes --repo=2 --repo2-retention-full=1 expire" 2>&1 | grep -E "expire full|remove|command end"
  pgbr --repo=2 info
} 2>&1 | tee "$SALIDA"
