#!/usr/bin/env bash
# Funciones comunes de los scripts de la Tarea 6. Se cargan con:  . k8s/scripts/comun.sh
export MSYS_NO_PATHCONV=1            # MSYS2 / Git Bash: no tocar rutas tipo /tls o /api
export PATH="$HOME/.linkerd2/bin:$PATH"
NS=logiandes
# En MSYS2/Git Bash, "pwd -W" da C:/Users/... : formato que entienden tanto bash como los
# programas de Windows (kubectl.exe, docker.exe) aunque MSYS_NO_PATHCONV esté activo.
RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && (pwd -W 2>/dev/null || pwd))"
SECRETOS="$RAIZ/.secretos"            # fuera de Git (.gitignore): contraseñas, claves y certificados
# Si Docker Desktop no publica bien la API de Kubernetes, scripts/plataforma/api-local.sh crea esta configuración alternativa
if [ -s "$SECRETOS/kubeconfig" ]; then export KUBECONFIG="$SECRETOS/kubeconfig"; fi
# Por dónde se llega al borde. Lo decide esperar_borde y queda en .secretos/borde:
#   127.0.0.1:443   el LoadBalancer que publica Docker Desktop
#   127.0.0.1:8443  nuestro balanceador externo (scripts/plataforma/balanceador.sh), con los 3 nodos detrás
#   contenedor      curl dentro de la red de Kubernetes, si Windows no deja pasar ninguno de los dos
BORDE="${BORDE:-$(cat "$SECRETOS/borde" 2>/dev/null || echo 127.0.0.1:8443)}"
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
curl_borde() {
  if [ "$BORDE" = contenedor ]; then   # la carpeta .secretos se ve dentro del contenedor como /secretos
    docker exec -u 0 borde-cliente curl -sS -4 --connect-to "::desktop-control-plane:30443" --cacert /secretos/ca.crt "${@/"$SECRETOS"//secretos}" < /dev/null
  else
    curl -sS --ssl-no-revoke --connect-to "::$BORDE" --cacert "$SECRETOS/ca.crt" "$@"
  fi
}
api()  { curl_borde "$@"; }
auth() { curl_borde "$@"; }

# Tras crear o reiniciar el gateway, los puertos tardan unos segundos. Prueba los caminos por turnos y exige
# 3 respuestas correctas seguidas por el mismo (máx. 3 min).
esperar_borde() {
  local bien=0 c="" vuelta
  for vuelta in $(seq 1 60); do
    c=$(auth -m 5 -o "$DESCARTE" -w '%{http_code}' https://auth.logiandes.local/realms/logiandes 2>/dev/null || true)
    if [ "$c" = 200 ]; then
      bien=$((bien + 1))
      if [ "$bien" -ge 3 ]; then echo "$BORDE" > "$SECRETOS/borde"; ok "borde accesible por $BORDE"; return 0; fi
      sleep 1; continue
    fi
    bien=0
    case "$BORDE" in 127.0.0.1:8443) BORDE=127.0.0.1:443;; 127.0.0.1:443) BORDE=contenedor;; *) BORDE=127.0.0.1:8443;; esac
    sleep 2
  done
  error "el borde no responde por ningún camino (último código: ${c:-ninguno})"; return 1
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
