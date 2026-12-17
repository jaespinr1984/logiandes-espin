#!/usr/bin/env bash
# Escalado a cero y arranque en frío: con facturación y notificaciones en 0 réplicas envía UN pedido y mide,
# segundo a segundo, cuánto tarda la SAGA en confirmarlo.   Uso: ./scaling/scripts/07-arranque-frio.sh [inicial|ajustada]
set -euo pipefail
. "$(dirname "$0")/comun.sh"
# shellcheck disable=SC1091
. "$SECRETOS/carga.env"
D="$RESULTADOS/arranque-frio-${1:-inicial}"; mkdir -p "$D"; LOG="$D/linea-de-tiempo.txt"
esperar_reposo
T=$(obtener_token pruebas-carga "$SECRETO_CARGA")
printf '{"cliente":"arranque-frio","origen":"Quito","destino":"Loja","peso_kg":100,"valor":500}' > "$SECRETOS/cuerpo.json"
{
  echo "Antes del pedido:"; $K get deploy facturacion rastreo notificaciones
  T0=$(date +%s)
  ID=$(api -X POST -H "Authorization: Bearer $T" -H "Content-Type: application/json" --data-binary "@$SECRETOS/cuerpo.json" \
       https://api.logiandes.local/api/pedidos | tr -d ' \n' | campo_json pedido_id)
  [ -n "$ID" ] || { echo "ERROR: no se creó el pedido"; exit 1; }
  echo; echo "t=0 s: pedido $ID aceptado"
  echo "segundos | facturacion listas | notificaciones listas | estado del pedido"
  FIN=""
  while :; do
    S=$(( $(date +%s) - T0 ))
    F=$($K get deploy facturacion -o jsonpath='{.status.readyReplicas}'); N=$($K get deploy notificaciones -o jsonpath='{.status.readyReplicas}')
    E=$(api -H "Authorization: Bearer $T" "https://api.logiandes.local/api/pedidos/$ID" | tr -d ' \n' | campo_json estado)
    echo "$S | ${F:-0} | ${N:-0} | $E"
    if [ "$E" = CONFIRMADO ] && [ "${N:-0}" -ge 1 ]; then FIN=ok; break; fi
    [ "$S" -gt 300 ] && break
    sleep 1
  done
  [ -n "$FIN" ] || echo "AVISO: no terminó en 300 s (posible reintento por el fallo simulado del 5 %)"
  echo; $K get events --sort-by=.lastTimestamp | grep -E 'ScaledObject|KEDAScale|Scaled (up|down)|facturacion|notificaciones' | tail -20 || true
} | tee "$LOG"
ok "línea de tiempo en $LOG"
