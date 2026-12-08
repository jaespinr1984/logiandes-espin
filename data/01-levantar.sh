#!/bin/bash
set -e
source "$(dirname "$0")/comun.sh"
if [ ! -f .env ]; then
  echo "Falta el archivo .env. Copia .env.example como .env y cambia las claves."
  exit 1
fi
docker compose up -d --build
echo "Esperando a que Patroni elija primario y creen las replicas..."
for i in $(seq 1 60); do
  if [ "$(patroni_list 2>/dev/null | grep -cE 'streaming|Leader')" = "3" ]; then
    break
  fi
  sleep 5
done
echo "Creando el bucket pgbackrest en MinIO..."
for i in $(seq 1 12); do
  CODIGO=$(docker exec pg-1 bash -c 'source /etc/pgbackrest-secretos.env && curl -s -o /dev/null -w "%{http_code}" --cacert /certs/ca.crt --aws-sigv4 "aws:amz:us-east-2:s3" --user "$PGBACKREST_REPO1_S3_KEY:$PGBACKREST_REPO1_S3_KEY_SECRET" -X PUT https://minio:9000/pgbackrest' || true)
  if [ "$CODIGO" = "200" ] || [ "$CODIGO" = "409" ]; then
    echo "Bucket listo"
    break
  fi
  sleep 5
done
patroni_list | tee "$EVID/patronictl-list.txt"
