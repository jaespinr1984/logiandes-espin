#!/bin/sh
# Espera a que los 3 nodos estén unidos y carga la topología (definiciones.json)
# en el clúster usando la API HTTP de administración.
set -e
API=http://rabbitmq1:15672/api
CRED="${RABBITMQ_ADMIN_USER:-admin}:${RABBITMQ_ADMIN_PASS:-admin}"

echo "Esperando a que el clúster tenga 3 nodos en ejecución..."
while true; do
  N=$(curl -s -u "$CRED" "$API/nodes" | grep -o '"running":true' | wc -l)
  echo "  nodos en ejecución: $N"
  [ "$N" -ge 3 ] && break
  sleep 3
done

echo "Cargando definiciones (exchanges, colas de quórum, bindings, usuarios, políticas)..."
curl -sf -u "$CRED" -H "content-type: application/json" -X POST \
  --data @/definiciones.json "$API/definitions"
echo ""
echo "Topología cargada correctamente."
