#!/usr/bin/env bash
# Prueba de humo: un pedido de extremo a extremo con token válido, comprobado en la base replicada.
# Uso: make test
set -euo pipefail
. "$(dirname "$0")/comun.sh"
esperar_borde
cargar_clientes
T=$(obtener_token integracion-farmasur "$SECRETO_FARMASUR"); [ -n "$T" ] || { error "sin token"; exit 1; }
C=$(api -o "$DESCARTE" -w '%{http_code}' https://api.logiandes.local/api/pedidos); [ "$C" = 401 ] || { error "sin token debía dar 401 y dio $C"; exit 1; }
ok "sin token: 401"
printf '{"cliente":"prueba-de-humo","origen":"Quito","destino":"Cuenca","peso_kg":120,"valor":450}' > "$SECRETOS/cuerpo.json"
INICIO=$(date +%s)
ID=$(api -D "$SECRETOS/cabeceras.txt" -X POST -H "X-Traza: completa" -H "Authorization: Bearer $T" -H "Content-Type: application/json" --data-binary "@$SECRETOS/cuerpo.json" \
  https://api.logiandes.local/api/pedidos | tr -d ' \n' | campo_json pedido_id)
[ -n "$ID" ] || { error "la API no creó el pedido"; exit 1; }
TRAZA=$(tr -d '\r' < "$SECRETOS/cabeceras.txt" | sed -n 's/^[Xx]-[Tt]race-[Ii]d: *//p')
ok "pedido $ID aceptado (traza ${TRAZA:-ninguna})"
for _ in $(seq 1 90); do
  R=$(sql_bd -F ' | ' -c "SELECT p.estado, coalesce((SELECT estado FROM facturacion.facturas f WHERE f.pedido_id=p.pedido_id LIMIT 1),'-'),
      coalesce((SELECT vehiculo FROM rastreo.asignaciones a WHERE a.pedido_id=p.pedido_id LIMIT 1),'-'),
      (SELECT count(*) FROM notificaciones.notificaciones n WHERE n.pedido_id=p.pedido_id) FROM pedidos.pedidos p WHERE p.pedido_id='$ID'" < /dev/null | tr -d '\r')
  case "$R" in CONFIRMADO*EMITIDA*" | 1") break;; esac
  sleep 1
done
echo "    pedido | factura | vehículo | notificaciones = $R   (primario: $(primario_bd), ~$(( $(date +%s) - INICIO )) s hasta verlo completo)"
case "$R" in CONFIRMADO*EMITIDA*" | 1") ok "flujo completo correcto";; *) error "el flujo no terminó en 3 min"; exit 1;; esac

# La misma traza debe incluir a los cinco servicios (Tempo) y aparecer en los registros (Loki)
[ -n "$TRAZA" ] || { error "la API no devolvió X-Trace-Id"; exit 1; }
MON=/api/v1/namespaces/monitoreo/services
S=""; N=0; L=0
for _ in $(seq 1 30); do
  sleep 3
  kubectl get --raw "$MON/tempo:3200/proxy/api/traces/$TRAZA" > "$SECRETOS/traza.json" 2>/dev/null || continue
  S=$(grep -oE '"(pedidos|orquestador|facturacion|rastreo|notificaciones)"' "$SECRETOS/traza.json" | sort -u | tr -d '"' | tr '\n' ' ' || true)
  N=$(grep -o '"spanId"' "$SECRETOS/traza.json" | wc -l || true)
  L=$(kubectl get --raw "$MON/loki:3100/proxy/loki/api/v1/query_range?limit=200&query=%7Bk8s_namespace_name%3D%22logiandes%22%7D%20%7C%3D%20%22$TRAZA%22" 2>/dev/null | grep -o 'trace_id' | wc -l || true)
  [ "$(echo "$S" | wc -w)" = 5 ] && [ "$L" -gt 0 ] && break
done
echo "    traza $TRAZA: $N tramos, servicios: $S"
echo "    registros en Loki con ese trace_id: $L"
cp "$SECRETOS/traza.json" "$EVID/traza-pedido.json" 2>/dev/null || true
{ echo "pedido $ID | traza $TRAZA | $N tramos | $S| registros: $L | $R"; } > "$EVID/traza-pedido.txt"
[ "$(echo "$S" | wc -w)" = 5 ] && [ "$L" -gt 0 ] || { error "la traza no cruza los cinco servicios o faltan registros"; exit 1; }
ok "traza distribuida completa y correlacionada con los registros"
