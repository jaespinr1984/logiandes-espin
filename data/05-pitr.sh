#!/bin/bash
set -e
source "$(dirname "$0")/comun.sh"
sql "INSERT INTO pedidos (cliente) SELECT 'cliente-pitr-' || g FROM generate_series(1, 50) g" > /dev/null
ESPERADO=$(sql "SELECT count(*) FROM pedidos")
sleep 2
OBJETIVO=$(sql "SELECT to_char(clock_timestamp() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US') || '+00'")
sleep 2
echo "Pedidos esperados: $ESPERADO"
echo "Instante objetivo (antes del error): $OBJETIVO"
echo "Ejecutando el borrado accidental: DELETE FROM pedidos (sin WHERE)"
sql "DELETE FROM pedidos" > /dev/null
echo "Pedidos tras el error: $(sql "SELECT count(*) FROM pedidos")"
docker exec -u postgres "$(primario)" bash -c 'source /etc/pgbackrest-secretos.env && pgbackrest --stanza=logiandes check'

INICIO=$(date +%s)
PITR_OBJETIVO="$OBJETIVO" docker compose --profile pitr run --rm -T restauracion
FIN=$(date +%s)
RESTAURADOS=$(tr -d '[:space:]' < "$EVID/pitr-conteo.txt")

{
  echo "Instante objetivo: $OBJETIVO"
  echo "Pedidos esperados: $ESPERADO"
  echo "Pedidos restaurados: $RESTAURADOS"
  echo "Tiempo total de restauracion (RTO PITR): $((FIN - INICIO)) s"
  if [ "$ESPERADO" = "$RESTAURADOS" ]; then echo "Verificacion: OK, los datos coinciden"; else echo "Verificacion: NO coinciden"; fi
} | tee "$EVID/pitr-resultado.txt"
