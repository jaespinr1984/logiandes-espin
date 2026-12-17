export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")"
EVID=${EVID_ALMACEN:-../evidencias/tarea4}
mkdir -p "$EVID" secretos ca-publica
if [ ! -f .env ]; then
  echo "Falta el archivo .env. Copia .env.example como .env y cambia las claves."
  exit 1
fi
set -a
source <(tr -d '\r' < .env)
set +a
S3=https://s3.datos.logiandes.local:9000

mcx() {
  docker exec cliente-s3 mc "$@"
}

subir() {
  docker exec -i cliente-s3 mc pipe "$1"
}

vault_root() {
  local token
  token=$(awk '/Initial Root Token/ {print $NF}' secretos/vault-init.txt | tr -d '\r')
  docker exec -e VAULT_TOKEN="$token" vault vault "$@"
}

kes_admin() {
  docker exec -e KES_SERVER=https://127.0.0.1:7373 -e KES_CLIENT_CERT=/certs/admin/public.crt -e KES_CLIENT_KEY=/certs/admin/private.key -e SSL_CERT_FILE=/certs/ca.crt kes /kes "$@"
}

titulo() {
  echo
  echo "===== $* ====="
}
