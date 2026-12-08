#!/bin/bash
source "$(dirname "$0")/comun.sh"
if [ ! -f secretos/vault-init.txt ]; then
  echo "No existe secretos/vault-init.txt (Vault aun no se inicializa)."
  exit 1
fi
for i in 1 2 3; do
  CLAVE=$(awk -v n="$i" '$0 ~ "Unseal Key "n":" {print $NF}' secretos/vault-init.txt | tr -d '\r')
  docker exec vault vault operator unseal "$CLAVE" > /dev/null
  echo "Clave de desellado $i de 3 aplicada"
done
docker exec vault vault status | grep -E "Sealed|Total Shares|Threshold|Storage Type"
