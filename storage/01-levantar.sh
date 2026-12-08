#!/bin/bash
set -e
source "$(dirname "$0")/comun.sh"
if ! docker network inspect logiandes-red-datos > /dev/null 2>&1; then
  echo "No existe la red logiandes-red-datos. Primero levanta la capa de datos de la Tarea 3:"
  echo "  cd ../data && ./01-levantar.sh"
  exit 1
fi

titulo "1. Certificados y Vault"
docker compose up -d certs vault
for i in $(seq 1 30); do
  RC=0
  docker exec vault vault status > /dev/null 2>&1 || RC=$?
  if [ "$RC" != "1" ]; then break; fi
  sleep 2
done

if ! docker exec vault vault status 2>/dev/null | grep -qE "Initialized +true"; then
  echo "Inicializando Vault (Shamir: 5 partes, umbral 3)..."
  docker exec vault vault operator init -key-shares=5 -key-threshold=3 > secretos/vault-init.txt
  echo "Claves de desellado y token raiz guardados en storage/secretos/vault-init.txt (NO se sube a Git)"
fi
if docker exec vault vault status 2>/dev/null | grep -qE "Sealed +true"; then
  ./desellar-vault.sh
fi

titulo "2. Configurar Vault para KES"
if ! vault_root secrets list | grep -q "^kv/"; then
  vault_root secrets enable -path=kv -version=1 kv
fi
if ! vault_root auth list | grep -q "^approle/"; then
  vault_root auth enable approle
fi
vault_root policy write kes /vault/politicas/kes.hcl
vault_root write auth/approle/role/kes token_policies=kes token_ttl=1h token_max_ttl=24h > /dev/null
if [ ! -f secretos/kes.env ]; then
  ROLE_ID=$(vault_root read -field=role_id auth/approle/role/kes/role-id | tr -d '\r')
  SECRET_ID=$(vault_root write -f -field=secret_id auth/approle/role/kes/secret-id | tr -d '\r')
  {
    echo "VAULT_ROLE_ID=$ROLE_ID"
    echo "VAULT_SECRET_ID=$SECRET_ID"
    docker compose run --rm --no-deps -T --entrypoint cat certs /certs-publicos/identidades.env | tr -d '\r'
  } > secretos/kes.env
fi

titulo "3. KES, MinIO (4 nodos) y cliente"
docker compose up -d kes minio1 minio2 minio3 minio4 cliente-s3
echo "Esperando a que el cluster MinIO este listo..."
for i in $(seq 1 40); do
  if docker exec cliente-s3 mc alias set logiandes "$S3" "$MINIO_ROOT_USER" "$MINIO_ROOT_PASSWORD" > /dev/null 2>&1 && docker exec cliente-s3 mc ready logiandes > /dev/null 2>&1; then
    break
  fi
  sleep 3
done
docker cp cliente-s3:/root/.mc/certs/CAs/ca.crt ca-publica/ca.crt

titulo "4. Evidencias"
mcx admin info logiandes | tee "$EVID/01-minio-admin-info.txt"
mcx admin kms key status logiandes | tee "$EVID/01-kms-estado.txt"
docker exec vault vault status | tee "$EVID/01-vault-estado.txt"
docker compose ps --format "table {{.Name}}\t{{.Image}}\t{{.Status}}" | tee "$EVID/01-contenedores.txt"
