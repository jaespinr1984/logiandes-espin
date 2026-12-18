#!/usr/bin/env bash
# ¿Por qué tarda la API? 90 s de carga suave mientras se mide CPU, memoria, intercambio, disco y esperas de PostgreSQL.
# No cambia nada.   Uso: bash scripts/plataforma/diagnostico-latencia.sh
set -uo pipefail
. "$(dirname "$0")/comun.sh"
D="$SECRETOS/latencia"; mkdir -p "$D"; exec > >(tee "$D/salida.txt") 2>&1
esperar_borde; cargar_clientes
T=$(obtener_token integracion-farmasur "$SECRETO_FARMASUR"); P=$(primario_bd); echo "primario $P"
sql_bd -c "SELECT pg_stat_statements_reset()" < /dev/null >/dev/null
maquina() { docker run --rm --privileged --pid host logiandes/servicios:pf5 sh -c '
  echo "carga: $(cat /proc/loadavg)"; grep -E "MemTotal|MemAvailable|SwapTotal|SwapFree|Dirty:|Writeback:" /proc/meminfo | tr -s " " | tr "\n" ";"; echo
  for f in cpu io memory; do [ -f /proc/pressure/$f ] && echo "presion $f: $(head -1 /proc/pressure/$f)"; done
  a=$(grep -E "^(pswpin|pswpout|pgmajfault)" /proc/vmstat | tr "\n" " "); c=$(head -1 /proc/stat); sleep 5
  echo "antes  $a"; echo "5 s    $(grep -E "^(pswpin|pswpout|pgmajfault)" /proc/vmstat | tr "\n" " ")"; echo "$c"; head -1 /proc/stat' < /dev/null; }
esperas() { sql_bd -F ' | ' -c "SELECT usename, state, wait_event_type, wait_event, count(*), max(round(extract(epoch FROM now()-xact_start)::numeric,2)) FROM pg_stat_activity WHERE state<>'idle' AND pid<>pg_backend_pid() GROUP BY 1,2,3,4 ORDER BY 5 DESC LIMIT 8" < /dev/null; }
echo "### En reposo"; maquina
mv -f "$D/fin" "$D/fin.ant" 2>/dev/null      # la marca de la ejecución anterior detendría la carga antes de empezar
: > "$D/curl.txt"
( for n in $(seq 1 400); do
    [ -f "$D/fin" ] && break
    api -m 20 -o "$DESCARTE.x" -w '%{http_code} %{time_connect} %{time_appconnect} %{time_total}\n' -X POST -H "Authorization: Bearer $T" -H "Content-Type: application/json" \
      -d '{"cliente":"diag-latencia","origen":"Quito","destino":"Loja","peso_kg":80,"valor":100}' https://api.logiandes.local/api/pedidos
  done > "$D/curl.txt" 2>&1 ) &
sleep 8
[ -s "$D/curl.txt" ] || { error "no se envió ningún pedido: la medición no sirve"; touch "$D/fin"; exit 1; }
for i in 1 2 3 4; do echo "### Con carga, muestra $i · $(date +%H:%M:%S)"; maquina; for _ in 1 2 3; do esperas; done; $K get hpa --no-headers; done
touch "$D/fin"; wait %1 2>/dev/null
echo "### Contenedores"; docker stats --no-stream --format '{{.Name}} cpu={{.CPUPerc}} mem={{.MemUsage}} disco={{.BlockIO}}'
echo "### Pods"; kubectl top pods -A --containers --sort-by=cpu | head -25
echo "### Sentencias más costosas"
sql_bd -F ' | ' -c "SELECT calls, round(mean_exec_time::numeric,1) media_ms, round(max_exec_time::numeric,1) max_ms, left(regexp_replace(query,'\s+',' ','g'),90) FROM pg_stat_statements ORDER BY total_exec_time DESC LIMIT 15" < /dev/null
echo "### Escritura a disco (fsync)"; docker exec "$P" sh -c 'pg_test_fsync -s 1 -f /var/lib/postgresql/data/prueba-fsync 2>&1 | sed -n 1,10p; rm -f /var/lib/postgresql/data/prueba-fsync'
echo "### Nodo de Patroni"; docker exec "$P" patronictl -c /etc/patroni/patroni.yml list
echo "### Respuestas (código, conexión, TLS, total)"; sort -k4 -n "$D/curl.txt" | awk '{a[NR]=$4; c[$1]++} END {print NR " pedidos; p50=" a[int(NR*.5)] " p95=" a[int(NR*.95)] " max=" a[NR]; for (k in c) print k, c[k]}'
echo "### Trazas lentas"
kubectl get --raw "/api/v1/namespaces/monitoreo/services/tempo:3200/proxy/api/search?limit=3&q=%7Bresource.service.name%3D%22pedidos%22%20%26%26%20name%3D%22POST%20%2Fapi%2Fpedidos%22%20%26%26%20duration%3E800ms%7D" > "$D/lentas.json"
for t in $(grep -oE '"traceID":"[^"]*"' "$D/lentas.json" | cut -d'"' -f4); do kubectl get --raw "/api/v1/namespaces/monitoreo/services/tempo:3200/proxy/api/traces/$t" > "$D/traza-$t.json"; echo "$t"; done
echo "FIN-LATENCIA"
