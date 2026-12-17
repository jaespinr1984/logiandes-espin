#!/bin/bash
# Respaldo VERIFICADO: restaura los datos reales desde MinIO en un contenedor aislado y los compara fila a fila
# (huella MD5) con el primario. No toca la base en producción.   Uso: ./05-pitr.sh
set -eo pipefail
source "$(dirname "$0")/comun.sh"
P=$(primario)
PUNTO="verificacion-$(date -u +%Y%m%d%H%M%S)"
CORTE=$(sql "SELECT now() - interval '10 seconds'" | tr -d '\r')
docker exec -i -u postgres "$P" psql -d logiandes -v ON_ERROR_STOP=1 -v corte="$CORTE" -tA -F ' ' < scripts/huella.sql | tr -d '\r' > "$EVID/huella-primario.txt"
sql "SELECT pg_create_restore_point('$PUNTO')" > /dev/null
docker exec -u postgres "$P" bash -c 'source /etc/pgbackrest-secretos.env && pgbackrest --stanza=logiandes check' > /dev/null   # espera a que el WAL llegue a MinIO
INICIO=$(date +%s)
PUNTO="$PUNTO" CORTE="$CORTE" docker compose --profile pitr run --rm -T restauracion | tr -d '\r' | tee "$EVID/restauracion.txt"
FIN=$(date +%s)
sed -n 's/^HUELLA //p' "$EVID/restauracion.txt" > "$EVID/huella-restaurada.txt"
{
  echo "Punto de restauración: $PUNTO   (datos creados hasta $CORTE)"
  echo "Primario:";   sed 's/^/  /' "$EVID/huella-primario.txt"
  echo "Restaurado:"; sed 's/^/  /' "$EVID/huella-restaurada.txt"
  echo "Duración de la restauración: $((FIN - INICIO)) s"
  if [ -s "$EVID/huella-restaurada.txt" ] && cmp -s "$EVID/huella-primario.txt" "$EVID/huella-restaurada.txt"; then
    echo "Verificación: OK, los datos coinciden"
  else echo "Verificación: NO coinciden"; fi
} | tee "$EVID/restauracion-resultado.txt"
grep -q "Verificación: OK" "$EVID/restauracion-resultado.txt"
