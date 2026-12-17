export MSYS_NO_PATHCONV=1
cd "$(dirname "$0")"
EVID=${EVID_DATOS:-../evidencias}
mkdir -p "$EVID"

nodo_vivo() {
  for n in pg-1 pg-2 pg-3; do
    if docker exec "$n" true > /dev/null 2>&1; then
      echo "$n"
      return
    fi
  done
}

primario() {
  docker exec "$(nodo_vivo)" patronictl -c /etc/patroni/patroni.yml list -f tsv | awk -F'\t' '$4=="Leader" {print $2}'
}

patroni_list() {
  docker exec "$(nodo_vivo)" patronictl -c /etc/patroni/patroni.yml list
}

sql() {
  docker exec -u postgres "$(primario)" psql -d logiandes -tAc "$1"
}
