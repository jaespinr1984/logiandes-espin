#!/usr/bin/env bash
# Genera (rota) los secretos de los clientes confidenciales del realm logiandes usando la API de
# administración de Keycloak, y los guarda en .secretos/clientes.env (fuera de Git).
# Uso: ./k8s/scripts/03-clientes-keycloak.sh
set -euo pipefail
. "$(dirname "$0")/comun.sh"
# shellcheck disable=SC1091
. "$SECRETOS/credenciales.env"
KC=https://auth.logiandes.local

paso "1/3 Token de administrador (realm master)"
esperar_borde
ADMIN=$(auth -X POST "$KC/realms/master/protocol/openid-connect/token" \
  -d grant_type=password -d client_id=admin-cli -d username=admin \
  --data-urlencode password="$KEYCLOAK_ADMIN_PASSWORD" | campo_json access_token)
[ -n "$ADMIN" ] || { error "no se obtuvo token de administrador (¿está el borde en https://localhost:443?)"; exit 1; }
ok "token de administrador obtenido"

paso "2/3 Rotando secretos de los clientes confidenciales"
rotar() {  # rotar <clientId>  -> imprime el nuevo secreto
  local id
  id=$(auth -H "Authorization: Bearer $ADMIN" "$KC/admin/realms/logiandes/clients?clientId=$1" \
       | sed -n 's/^\[{"id":"\([^"]*\)".*/\1/p')
  [ -n "$id" ] || { error "cliente $1 no encontrado"; exit 1; }
  # "Content-Length: 0": un POST sin cuerpo y sin esa cabecera viola el protocolo (regla 920180 del CRS)
  auth -X POST -H "Content-Length: 0" -H "Authorization: Bearer $ADMIN" "$KC/admin/realms/logiandes/clients/$id/client-secret" \
    | campo_json value
}
{
  echo "SECRETO_FARMASUR=$(rotar integracion-farmasur)"
  echo "SECRETO_AUDITORIA=$(rotar auditoria-reportes)"
  echo "SECRETO_CADUCIDAD=$(rotar pruebas-caducidad)"
} > "$SECRETOS/clientes.env"
ok "secretos guardados en .secretos/clientes.env"

paso "3/3 Prueba: token de integracion-farmasur y llamada a la API"
cargar_clientes
TOKEN=$(obtener_token integracion-farmasur "$SECRETO_FARMASUR")
[ -n "$TOKEN" ] || { error "no se obtuvo token de integracion-farmasur"; exit 1; }
echo "    Contenido del token (claims):"
echo "$TOKEN" | cut -d. -f2 | tr '_-' '/+' | { b=$(cat); while [ $(( ${#b} % 4 )) -ne 0 ]; do b="$b="; done; echo "$b"; } \
  | base64 -d 2>/dev/null | sed 's/,/,\n      /g' | grep -E '"(iss|aud|exp|azp|realm_access|roles)"' | sed 's/^/      /'
echo -n "    GET /api/pedidos sin token  -> "; api -o "$DESCARTE" -w '%{http_code}\n' https://api.logiandes.local/api/pedidos
echo -n "    GET /api/pedidos con token  -> "; api -o "$DESCARTE" -w '%{http_code}\n' -H "Authorization: Bearer $TOKEN" https://api.logiandes.local/api/pedidos
