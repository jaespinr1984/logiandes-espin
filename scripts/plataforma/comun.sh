#!/usr/bin/env bash
# Funciones del proyecto final (usa las de k8s/ y scaling/)
. "$(dirname "${BASH_SOURCE[0]}")/../../scaling/scripts/comun.sh"
EVID="$RAIZ/evidencias/final"; mkdir -p "$EVID" "$SECRETOS"
PASOS="$SECRETOS/pf-pasos.txt"; TIEMPOS="$SECRETOS/pf-tiempos.txt"
NODOS_MIN="${NODOS_MIN:-3}"
export EVID_DATOS="$EVID/datos" EVID_ALMACEN="$EVID/almacen"
mkdir -p "$EVID_DATOS" "$EVID_ALMACEN"
aleatorio() { head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n'; }

# Nodo primario de PostgreSQL y consulta SQL en él
primario_bd() {
  local n
  for n in pg-1 pg-2 pg-3; do
    docker exec "$n" true >/dev/null 2>&1 || continue
    docker exec "$n" patronictl -c /etc/patroni/patroni.yml list -f tsv 2>/dev/null | tr -d '\r' | awk -F'\t' '$4=="Leader"{print $2}'
    return
  done
}
sql_bd() { docker exec -i -u postgres "$(primario_bd)" psql -d logiandes -v ON_ERROR_STOP=1 -qtA "$@"; }
