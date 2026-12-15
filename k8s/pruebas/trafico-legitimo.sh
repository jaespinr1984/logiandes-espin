#!/usr/bin/env bash
# Paso 1: tráfico LEGÍTIMO realista para descubrir falsos positivos del CRS.
# Ejecútalo con el WAF en DetectionOnly (registra pero no bloquea) y luego mira:
#   ./k8s/pruebas/waf-hallazgos.sh
# Uso: ./k8s/pruebas/trafico-legitimo.sh
set -uo pipefail
. "$(dirname "$0")/../scripts/comun.sh"
cargar_clientes
TOKEN=$(obtener_token integracion-farmasur "$SECRETO_FARMASUR")
[ -n "$TOKEN" ] || { error "no se obtuvo token"; exit 1; }

# Direcciones y observaciones reales que escriben los clientes (apóstrofes, guiones, ;, #, <, &...)
DIRECCIONES=(
  "Av. 10 de Agosto N37-232 y Villalengua, Edif. 'Torre Azul' of. 402"
  "Calle Bolívar 3-45 entre Borrero y Hermano Miguel -- junto a la farmacia"
  "Km 4.5 vía a Daule, bodega #3; galpón 'El Sol'"
  "Urb. Los Ceibos, Mz. 12 Villa 7 (frente al parque)"
  "Av. Amazonas y Naciones Unidas, C.C. Quicentro, local 1-23"
)
OBSERVACIONES=(
  "Entregar a la Sra. O'Brien; llamar antes al 099-555-1234"
  "Horario de recepción 08:00-12:00 & 14:00-17:00, NO los sábados"
  "Cajas frágiles: ¡no apilar! <urgente> dejar en recepción"
  "Si no hay nadie, dejar con el guardia -- firma y sello obligatorios"
  "Producto refrigerado (2-8 °C). Seleccionar la puerta trasera o la del 'andén 2'"
)
CODIGOS=""
for i in 0 1 2 3 4; do
  cuerpo=$(printf '{"cliente":"farmasur","origen":"Quito","destino":"Guayaquil","peso_kg":%d,"valor":%d,"direccion_entrega":"%s","observaciones":"%s"}' \
           $((100 + i * 50)) $((500 + i * 300)) "${DIRECCIONES[$i]}" "${OBSERVACIONES[$i]}")
  # El cuerpo va en un archivo: si se pasa como argumento, Windows convierte las tildes y la ñ a
  # su página de códigos (no UTF-8) y el JSON llega inválido.
  printf '%s' "$cuerpo" > "$SECRETOS/cuerpo.json"
  c=$(api -o "$DESCARTE" -w '%{http_code}' -X POST -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json; charset=utf-8" \
        --data-binary "@$SECRETOS/cuerpo.json" https://api.logiandes.local/api/pedidos)
  echo "    POST pedido $((i + 1)) -> $c   (${OBSERVACIONES[$i]})"
  CODIGOS="$CODIGOS $c"
done
for q in "destino=Guayaquil" "cliente=farmasur&orden=fecha" "busqueda=Av. 10 de Agosto"; do
  c=$(api -o "$DESCARTE" -w '%{http_code}' -G -H "Authorization: Bearer $TOKEN" --data-urlencode "${q%%=*}=${q#*=}" https://api.logiandes.local/api/pedidos)
  echo "    GET  /api/pedidos?$q -> $c"
done
echo
echo "Siguiente: ./k8s/pruebas/waf-hallazgos.sh   (reglas del CRS que se dispararon con tráfico legítimo)"
