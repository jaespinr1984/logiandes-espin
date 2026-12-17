#!/usr/bin/env bash
# Funciones comunes de los scripts de la Tarea 6. Se cargan con:  . k8s/scripts/comun.sh
export MSYS_NO_PATHCONV=1            # MSYS2 / Git Bash: no tocar rutas tipo /tls o /api
export PATH="$HOME/.linkerd2/bin:$PATH"
NS=logiandes
# En MSYS2/Git Bash, "pwd -W" da C:/Users/... : formato que entienden tanto bash como los
# programas de Windows (kubectl.exe, docker.exe) aunque MSYS_NO_PATHCONV esté activo.
RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && (pwd -W 2>/dev/null || pwd))"
SECRETOS="$RAIZ/.secretos"            # fuera de Git (.gitignore): contraseñas, claves y certificados
IP_BORDE="${IP_BORDE:-127.0.0.1}"
# El curl de Windows no puede escribir en /dev/null: las respuestas que no interesan van aquí
DESCARTE="$SECRETOS/ultima-respuesta.txt"     # Docker Desktop publica el LoadBalancer en localhost:443

# Ruta en formato que entiende Docker Desktop desde MSYS2 (C:/Users/...) o Linux/Mac
ruta_docker() { (cd "$1" && (pwd -W 2>/dev/null || pwd)); }

paso() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
ok()   { printf '\033[1;32m    OK\033[0m %s\n' "$*"; }
error(){ printf '\033[1;31m    ERROR\033[0m %s\n' "$*"; }

# curl contra el borde, con el nombre correcto (SNI) y verificando el certificado con nuestra CA
# --ssl-no-revoke: el curl de Windows (Schannel) exige consultar la lista de revocación (CRL),
# que nuestra CA de laboratorio no publica. El certificado SÍ se valida contra .secretos/ca.crt.
api()  { curl -sS --ssl-no-revoke --resolve "api.logiandes.local:443:$IP_BORDE"  --cacert "$SECRETOS/ca.crt" "$@"; }
auth() { curl -sS --ssl-no-revoke --resolve "auth.logiandes.local:443:$IP_BORDE" --cacert "$SECRETOS/ca.crt" "$@"; }

# Tras crear o reiniciar el gateway, Docker Desktop tarda unos segundos en publicar el puerto 443.
# Exige 3 respuestas correctas seguidas antes de continuar (máx. 3 min).
esperar_borde() {
  local bien=0 c
  for _ in $(seq 1 90); do
    c=$(auth -m 5 -o "$DESCARTE" -w '%{http_code}' https://auth.logiandes.local/realms/logiandes 2>/dev/null || true)
    if [ "$c" = 200 ]; then bien=$((bien + 1)); else bien=0; fi
    [ "$bien" -ge 3 ] && return 0
    sleep 2
  done
  error "el borde no responde en https://localhost:443 (último código: ${c:-ninguno})"; return 1
}

# Extrae un campo de texto de un JSON simple (sin depender de jq)
campo_json() { sed -n "s/.*\"$1\":\"\([^\"]*\)\".*/\1/p" | head -1; }

# Token OIDC con credenciales de cliente:  obtener_token <client_id> <client_secret>
obtener_token() {
  auth -X POST "https://auth.logiandes.local/realms/logiandes/protocol/openid-connect/token" \
    -d grant_type=client_credentials -d client_id="$1" --data-urlencode client_secret="$2" \
    | campo_json access_token
}

cargar_clientes() {
  if [ ! -f "$SECRETOS/clientes.env" ]; then
    error "Falta $SECRETOS/clientes.env: ejecuta antes k8s/scripts/03-clientes-keycloak.sh"; exit 1
  fi
  # shellcheck disable=SC1091
  . "$SECRETOS/clientes.env"
}
