#!/usr/bin/env bash
# Funciones de la Tarea 7 (usa las de la Tarea 6).
. "$(dirname "${BASH_SOURCE[0]}")/../../k8s/scripts/comun.sh"
export MSYS2_ARG_CONV_EXCL="*"       # equivalente de MSYS_NO_PATHCONV en MSYS2: no convertir /api, /repo...
K="kubectl -n $NS"
# Corrección pendiente: se aplica una sola vez, antes de la siguiente prueba de carga (ver 09-correccion.sh)
if [ "$(basename "$0")" = 08-prueba.sh ] && [ -f "$SECRETOS/t7-correccion" ]; then
  bash "$RAIZ/scaling/scripts/09-correccion.sh" || exit 1
fi
RESULTADOS="$RAIZ/load/resultados"
BASE="${BASE:-8}"                                  # carga media (solicitudes/s)
K6_IMAGEN=grafana/k6:0.57.0
PROM=/api/v1/namespaces/monitoreo/services/kps-prometheus:9090/proxy

# python_ <argumentos>: ejecuta Python con matplotlib en un contenedor (no hace falta instalarlo)
python_() {
  docker image inspect logiandes/analisis:t7 >/dev/null 2>&1 || docker build -q -t logiandes/analisis:t7 "$RAIZ/load/analisis" >/dev/null
  docker run --rm -i -v "$(ruta_docker "$RAIZ"):/repo" -w /repo logiandes/analisis:t7 python "$@"
}

# Consulta instantánea a Prometheus; la expresión debe venir ya codificada para URL
prom_valor() { kubectl get --raw "$PROM/api/v1/query?query=$1" 2>/dev/null | sed -n 's/.*"value":\[[^,]*,"\([^"]*\)"\].*/\1/p' || true; }

# exportar_prometheus <inicio> <fin> <carpeta>: guarda cada consulta de load/consultas.txt como JSON (paso de 5 s)
exportar_prometheus() {
  mkdir -p "$3/crudo"
  python_ load/analisis/urls.py "$1" "$2" | tr -d '\r' > "$3/crudo/urls.txt"
  while IFS=$'\t' read -r nombre ruta; do
    [ -n "$nombre" ] || continue
    if kubectl get --raw "$PROM$ruta" < /dev/null > "$3/crudo/$nombre.json"; then :; else error "consulta $nombre"; fi
  done < "$3/crudo/urls.txt"
  rm -f "$3/crudo/urls.txt"
}

# limite_borde prueba|normal: el borde limita a 10 sol./s por IP (Tarea 6) y k6 usa UNA sola IP.
# Durante la prueba se amplía el límite; al terminar SIEMPRE se restaura el del repositorio.
limite_borde() {
  local dir="$RAIZ/k8s/gateway"
  if [ "$1" = prueba ]; then
    sed -e 's/rate=10r\/s/rate=500r\/s/' -e 's/zone=api_por_ip burst=20/zone=api_por_ip burst=500/' \
      "$dir/default.conf.template" > "$SECRETOS/default.conf.template"
    dir="$SECRETOS"
  fi
  $K create configmap gateway-nginx --from-file="default.conf.template=$dir/default.conf.template" \
    --from-file="$RAIZ/k8s/gateway/REQUEST-900-EXCLUSION-RULES-BEFORE-CRS.conf" \
    --dry-run=client -o yaml | kubectl apply -f - >/dev/null
  $K rollout restart deployment/gateway >/dev/null
  $K rollout status deployment/gateway --timeout=180s >/dev/null
  esperar_borde
  ok "límite de tasa del borde: $1"
  if [ "$1" = prueba ]; then elegir_red_k6; fi
}

# elegir_red_k6: el contenedor de k6 puede llegar al borde por varios caminos. Por host-gateway sale a Windows
# y vuelve a entrar, y parte de las conexiones nuevas no llegaba a abrirse (errores ajenos a LogiAndes).
# Prueba 100 conexiones por cada camino y usa el primero sin fallos. Queda registrado en red-k6.txt.
RED_K6=""
elegir_red_k6() {
  local ip red destino fallos mejor=101
  ip=$($K get svc gateway -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
  docker image inspect logiandes/analisis:t7 >/dev/null 2>&1 || docker build -q -t logiandes/analisis:t7 "$RAIZ/load/analisis" >/dev/null
  echo "## $(date)" >> "$RESULTADOS/red-k6.txt"
  for c in "host ${ip:-127.0.0.1}" "host 127.0.0.1" "bridge host-gateway"; do
    red=${c% *}; destino=${c#* }
    fallos=$(docker run --rm -i --network "$red" --add-host "api.logiandes.local:$destino" -v "$(ruta_docker "$RAIZ/load"):/load:ro" \
      logiandes/analisis:t7 python /load/analisis/conexiones.py 100 < /dev/null 2>/dev/null | tr -d '\r' || true)
    fallos=${fallos:-100}
    echo "red=$red destino=$destino: $fallos de 100 conexiones nuevas fallidas" | tee -a "$RESULTADOS/red-k6.txt"
    if [ "$fallos" -lt "$mejor" ]; then
      mejor=$fallos
      RED_K6="--network $red --add-host api.logiandes.local:$destino --add-host auth.logiandes.local:$destino"
    fi
    # En la primera ejecución prueba los tres caminos (evidencia); después se queda con el primero sin fallos
    if [ "$mejor" = 0 ] && [ -f "$SECRETOS/red-k6-comparada" ]; then break; fi
  done
  touch "$SECRETOS/red-k6-comparada"
  [ "$mejor" -le 100 ] && [ -n "$RED_K6" ] || { error "ningún camino llega al borde"; return 1; }
  ok "k6 usará: $RED_K6 ($mejor fallos de 100)"
}

# Primer campo "id" de un JSON (campo_json toma el último)
campo_json_primero() { grep -o "\"$1\":\"[^\"]*\"" | head -1 | cut -d'"' -f4; }

replicas() { $K get deployment "$1" -o jsonpath='{.spec.replicas}'; }
mensajes_en_cola() { prom_valor 'sum(max%20by(queue)(rabbitmq_detailed_queue_messages%7Bqueue%3D~%22q%5B.%5D.*%22%2Cqueue%21~%22.*dlq%22%7D))'; }

# Espera a que no queden mensajes y las réplicas vuelvan al mínimo (máx. 20 min)
esperar_reposo() {
  echo -n "    Esperando reposo (colas vacías, consumidores en 0, API en 2)"
  local m r
  for _ in $(seq 1 120); do
    m=$(mensajes_en_cola); r="$(replicas pedidos)-$(replicas facturacion)-$(replicas notificaciones)"
    if [ "${m:-x}" = 0 ] && [ "$r" = "2-0-0" ]; then echo " listo"; return 0; fi
    echo -n "."; sleep 10
  done
  echo; error "no se llegó al reposo (mensajes=${m:-?}, pedidos-facturacion-notificaciones=$r); se continúa"
}

# Espera solo a que se vacíen las colas (máx. 20 min)
esperar_colas() {
  echo -n "    Esperando colas vacías"
  local m
  for _ in $(seq 1 120); do
    m=$(mensajes_en_cola); if [ "${m:-x}" = 0 ]; then echo " listo"; return 0; fi
    echo -n " ${m:-?}"; sleep 10
  done
  echo; error "quedan ${m:-?} mensajes; se continúa"
}

# correr_k6 <perfil> <carpeta>
correr_k6() {
  [ -f "$SECRETOS/carga.env" ] || { error "falta .secretos/carga.env: ejecuta 03-cliente-carga.sh"; exit 1; }
  # shellcheck disable=SC1091
  . "$SECRETOS/carga.env"
  local c=0
  docker run --rm -i -u 0 $RED_K6 \
    -v "$(ruta_docker "$RAIZ/load"):/load:ro" -v "$(ruta_docker "$2"):/salida" -v "$(ruta_docker "$SECRETOS")/ca.crt:/ca.crt:ro" \
    -e SSL_CERT_FILE=/ca.crt -e PERFIL="$1" -e BASE="$BASE" -e SECRETO="$SECRETO_CARGA" \
    "$K6_IMAGEN" run --quiet --log-output=file=/salida/k6-errores.log --out csv=/salida/k6.csv.gz /load/escenarios.js < /dev/null \
    | tee "$2/k6-consola.txt" || c=${PIPESTATUS[0]}
  # 99 = la prueba terminó pero no cumplió un umbral (SLO): es un resultado válido, no un fallo
  [ "$c" = 0 ] || [ "$c" = 99 ] || { error "k6 terminó con código $c"; return 1; }
}
