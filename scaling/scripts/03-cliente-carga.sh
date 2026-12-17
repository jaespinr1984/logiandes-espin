#!/usr/bin/env bash
# Crea en Keycloak el cliente "pruebas-carga" (rol cliente-corporativo, token de 90 min) para que k6 use un
# solo token por prueba. El secreto es aleatorio y queda en .secretos/carga.env. Bórralo con:  ... borrar
# La API de administración se usa por port-forward: no se expone nada nuevo en el borde.
set -euo pipefail
. "$(dirname "$0")/comun.sh"
# shellcheck disable=SC1091
. "$SECRETOS/credenciales.env"
P=18080; KC=http://127.0.0.1:$P
$K port-forward deploy/keycloak $P:8080 > "$SECRETOS/pf.log" 2>&1 & PF=$!
trap 'kill $PF 2>/dev/null || true' EXIT
for _ in $(seq 1 30); do curl -s -o "$DESCARTE" "$KC/realms/logiandes" && break; sleep 1; done
A=$(curl -sS -X POST "$KC/realms/master/protocol/openid-connect/token" -d grant_type=password -d client_id=admin-cli \
    -d username=admin --data-urlencode password="$KEYCLOAK_ADMIN_PASSWORD" | campo_json access_token)
[ -n "$A" ] || { error "no se obtuvo token de administrador"; exit 1; }
adm() { curl -sS -H "Authorization: Bearer $A" -H "Content-Type: application/json" "$@"; }
R=$KC/admin/realms/logiandes
id_cliente() { adm "$R/clients?clientId=pruebas-carga" | sed -n 's/^\[{"id":"\([^"]*\)".*/\1/p'; }
ID=$(id_cliente); if [ -n "$ID" ]; then adm -X DELETE "$R/clients/$ID"; fi
if [ "${1:-}" = borrar ]; then rm -f "$SECRETOS/carga.env"; ok "cliente pruebas-carga eliminado"; exit 0; fi

S=$(head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n')
cat > "$SECRETOS/cliente.json" <<JSON
{"clientId":"pruebas-carga","name":"Pruebas de carga (Tarea 7)","publicClient":false,"secret":"$S",
 "standardFlowEnabled":false,"directAccessGrantsEnabled":false,"serviceAccountsEnabled":true,
 "attributes":{"access.token.lifespan":"5400"},
 "protocolMappers":[{"name":"audiencia-api-pedidos","protocol":"openid-connect","protocolMapper":"oidc-audience-mapper",
   "config":{"included.client.audience":"api-pedidos","access.token.claim":"true","id.token.claim":"false"}}]}
JSON
adm -X POST "$R/clients" --data-binary "@$SECRETOS/cliente.json"; rm -f "$SECRETOS/cliente.json"
ID=$(id_cliente); [ -n "$ID" ] || { error "no se creó el cliente"; exit 1; }
U=$(adm "$R/clients/$ID/service-account-user" | campo_json_primero id)
adm "$R/roles/cliente-corporativo" | { printf '['; cat; printf ']'; } > "$SECRETOS/rol.json"
adm -X POST "$R/users/$U/role-mappings/realm" --data-binary "@$SECRETOS/rol.json"; rm -f "$SECRETOS/rol.json"
echo "SECRETO_CARGA=$S" > "$SECRETOS/carga.env"
T=$(obtener_token pruebas-carga "$S")
C=$(api -o "$DESCARTE" -w '%{http_code}' -H "Authorization: Bearer $T" https://api.logiandes.local/api/pedidos)
[ "$C" = 200 ] || { error "la API respondió $C con el token de pruebas-carga"; exit 1; }
ok "cliente pruebas-carga listo (API: $C)"
