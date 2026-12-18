#!/usr/bin/env bash
# Funciones de los experimentos de resiliencia. Todos siguen el mismo método: carga media constante, un fallo, recuperación,
# y comprobación en la base de que no se perdió ningún pedido confirmado al cliente.
export BASE="${BASE:-5}"
. "$(dirname "${BASH_SOURCE[0]}")/../scripts/plataforma/comun.sh"
ahora() { date +%s; }
marca() { echo "$1;$(ahora)" >> "$D/hitos.csv"; paso "$(date +%H:%M:%S) $2"; }

empezar() {   # empezar <nombre> <duración de la carga>
  NOMBRE="$1"; D="$EVID/caos/$1"; mkdir -p "$D"; : > "$D/hitos.csv"
  esperar_reposo
  # La carga entra por el balanceador externo, como un cliente real: si cae un nodo, él debe retirarlo
  local ip; ip=$(docker inspect -f '{{(index .NetworkSettings.Networks "kind").IPAddress}}' borde-lb)
  RED_K6="--network kind --add-host api.logiandes.local:$ip --add-host auth.logiandes.local:$ip"
  INI=$(ahora)
  # shellcheck disable=SC1091
  . "$SECRETOS/carga.env"
  docker rm -f k6-caos >/dev/null 2>&1 || true
  # shellcheck disable=SC2086
  docker run -d --name k6-caos -u 0 $RED_K6 -v "$(ruta_docker "$RAIZ/load"):/load:ro" -v "$(ruta_docker "$D"):/salida" \
    -v "$(ruta_docker "$SECRETOS")/ca.crt:/ca.crt:ro" -e SSL_CERT_FILE=/ca.crt -e PERFIL=constante -e DURACION="$2" -e BASE="$BASE" \
    -e ACK=1 -e SECRETO="$SECRETO_CARGA" "$K6_IMAGEN" run --quiet --log-output=file=/salida/k6.log --out csv=/salida/k6.csv /load/escenarios.js >/dev/null
  marca inicio "Carga constante de $BASE solicitudes/s ($2)"
  sleep 75                                         # régimen estable antes del fallo
}

terminar() {
  docker wait k6-caos >/dev/null; docker logs k6-caos > "$D/k6-resumen.txt" 2>&1; docker rm k6-caos >/dev/null
  marca fin_carga "Carga terminada; se espera a que se vacíen las colas"
  esperar_colas
  sleep 15
  # Todo pedido confirmado al cliente (201) debe existir y haber terminado su SAGA, con una sola factura
  { echo "CREATE TEMP TABLE ack(pedido_id uuid); COPY ack FROM STDIN;"
    grep -oE 'ACK [0-9a-f-]{36}' "$D/k6.log" | cut -d' ' -f2; echo '\.'
    cat "$RAIZ/chaos/comprobacion.sql"; } | sql_bd -F ';' | tr -d '\r' | tee "$D/comprobacion.csv"
  exportar_prometheus "$INI" "$(ahora)" "$D"
  kubectl -n monitoreo logs deploy/guardia --since-time="$(date -u -d "@$INI" +%Y-%m-%dT%H:%M:%SZ)" > "$D/avisos.txt" 2>&1 || true
  python_ chaos/analizar.py "evidencias/final/caos/$NOMBRE" | tee "$D/resultado.txt"
}
