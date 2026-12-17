#!/usr/bin/env bash
# Paso 4: plan de pruebas de seguridad (Tabla 1 del enunciado) contra NUESTRO propio entorno.
# Cada prueba muestra la solicitud, la respuesta y el registro del control que actuó.
# Todo queda guardado en pruebas/resultados/seguridad-<fecha>.log
# Uso: ./k8s/pruebas/seguridad.sh            (o una sola prueba: ./k8s/pruebas/seguridad.sh 3)
set -uo pipefail
. "$(dirname "$0")/../scripts/comun.sh"
cargar_clientes
SOLO="${1:-todas}"
mkdir -p "$RAIZ/pruebas/resultados"
LOG="$RAIZ/pruebas/resultados/seguridad-$(date +%Y%m%d-%H%M%S).log"
exec > >(tee -a "$LOG") 2>&1
API=https://api.logiandes.local/api/pedidos
K="kubectl -n $NS"
RESUMEN=()

titulo() { printf '\n\033[1;33m################ PRUEBA %s ################\033[0m\n' "$*"; }
esperar() {  # esperar <nombre> <esperado> <obtenido>
  if [ "$2" = "$3" ]; then RESUMEN+=("OK      | $1 | esperado $2 | obtenido $3"); ok "$1: $3";
  else RESUMEN+=("REVISAR | $1 | esperado $2 | obtenido $3"); error "$1: esperado $2, obtenido $3"; fi
}
corre() { [ "$SOLO" = "todas" ] || [ "$SOLO" = "$1" ]; }

T_CLIENTE=$(obtener_token integracion-farmasur "$SECRETO_FARMASUR")
T_AUDITOR=$(obtener_token auditoria-reportes "$SECRETO_AUDITORIA")
[ -n "$T_CLIENTE" ] && [ -n "$T_AUDITOR" ] || { error "no se pudieron obtener los tokens"; exit 1; }

titulo "0 · Control positivo: tráfico legítimo con token válido"
c=$(api -o "$DESCARTE" -w '%{http_code}' -H "Authorization: Bearer $T_CLIENTE" "$API"); esperar "GET con token cliente-corporativo" 200 "$c"

if corre 1; then
  titulo "1 · Inyección SQL  ->  403 del WAF"
  echo "    curl \"$API?id=1' OR '1'='1\""
  c=$(api -o "$DESCARTE" -w '%{http_code}' -H "Authorization: Bearer $T_CLIENTE" "$API?id=1%27%20OR%20%271%27=%271"); esperar "Inyección SQL" 403 "$c"
  sleep 2; echo "    Registro de ModSecurity (reglas del CRS):"
  $K logs deploy/gateway -c gateway --since=1m | grep -oE '\[id "9[0-9]{5}"\] \[rev "[^"]*"\] \[msg "[^"]*"\]|"ruleId":"9[0-9]{5}"' | sort -u | sed 's/^/      /'
fi

if corre 2; then
  titulo "2 · XSS  ->  403 del WAF"
  echo "    curl \"$API?q=<script>alert(1)</script>\""
  c=$(api -o "$DESCARTE" -w '%{http_code}' -H "Authorization: Bearer $T_CLIENTE" "$API?q=%3Cscript%3Ealert(1)%3C%2Fscript%3E"); esperar "XSS" 403 "$c"
  sleep 2; echo "    Registro de ModSecurity (reglas del CRS):"
  $K logs deploy/gateway -c gateway --since=1m | grep -oE '\[id "94[0-9]{4}"\] \[rev "[^"]*"\] \[msg "[^"]*"\]|"ruleId":"94[0-9]{4}"' | sort -u | sed 's/^/      /'
fi

if corre 3; then
  titulo "3 · Ráfaga (HTTP flood): 200 solicitudes/s durante 30 s desde una IP  ->  429"
  docker run --rm -i --add-host api.logiandes.local:host-gateway -e TOKEN="$T_CLIENTE" grafana/k6:0.57.0 run --quiet - \
    < "$RAIZ/k8s/pruebas/rafaga.js" | grep -E 'respuestas_|http_req_duration|http_reqs' | sed 's/^/    /'
  echo "    Registro del borde (limit_req):"
  $K logs deploy/gateway -c gateway --since=1m | grep -c 'limiting requests' | sed 's/^/      solicitudes limitadas registradas: /'
  echo -n "    ¿Servicio estable tras la ráfaga? GET -> "
  sleep 2; c=$(api -o "$DESCARTE" -w '%{http_code}' -H "Authorization: Bearer $T_CLIENTE" "$API"); echo "$c"; esperar "Servicio estable tras ráfaga" 200 "$c"
fi

if corre 4; then
  titulo "4 · Sin token / token alterado / token caducado  ->  401"
  c=$(api -o "$DESCARTE" -w '%{http_code}' "$API"); esperar "Sin token" 401 "$c"
  ALTERADO="${T_CLIENTE%?????}AAAAA"
  c=$(api -o "$DESCARTE" -w '%{http_code}' -H "Authorization: Bearer $ALTERADO" "$API"); esperar "Token con firma alterada" 401 "$c"
  T_CORTO=$(obtener_token pruebas-caducidad "$SECRETO_CADUCIDAD")
  echo "    Token de 10 s obtenido; esperando 20 s a que caduque..."; sleep 20
  c=$(api -o "$DESCARTE" -w '%{http_code}' -H "Authorization: Bearer $T_CORTO" "$API"); esperar "Token caducado" 401 "$c"
  echo "    Registro del servicio de pedidos:"
  $K logs deploy/pedidos -c pedidos --since=1m | grep -E '"401 ' | tail -3 | sed 's/^/      /'
fi

if corre 5; then
  titulo "5 · Rol insuficiente: token de auditor contra operación de escritura  ->  403"
  CUERPO='{"cliente":"auditoria","origen":"Quito","destino":"Loja","peso_kg":10,"valor":10}'
  c=$(api -o "$DESCARTE" -w '%{http_code}' -H "Authorization: Bearer $T_AUDITOR" "$API"); esperar "Auditor LEE (permitido)" 200 "$c"
  c=$(api -o "$DESCARTE" -w '%{http_code}' -X POST -H "Authorization: Bearer $T_AUDITOR" -H "Content-Type: application/json" -d "$CUERPO" "$API"); esperar "Auditor ESCRIBE (denegado)" 403 "$c"
  c=$(api -o "$DESCARTE" -w '%{http_code}' -X POST -H "Authorization: Bearer $T_CLIENTE" -H "Content-Type: application/json" -d "$CUERPO" "$API"); esperar "Cliente corporativo ESCRIBE (permitido)" 201 "$c"
  echo "    Registro del servicio de pedidos:"
  $K logs deploy/pedidos -c pedidos --since=1m | grep -E '"403 ' | tail -2 | sed 's/^/      /'
fi

if corre 6; then
  titulo "6 · Conexión sin certificado: pod FUERA de la malla llama a facturación  ->  rechazada"
  echo "    (Se usa /salud/detalle: Linkerd siempre deja pasar la ruta exacta de la sonda de kubelet, /salud)"
  echo -n "    Política de entrada del proxy de facturación: "
  $K get pod -l app=facturacion -o jsonpath='{range .items[0].spec.initContainers[*]}{range .env[?(@.name=="LINKERD2_PROXY_INBOUND_DEFAULT_POLICY")]}{.value}{end}{end}{range .items[0].spec.containers[*]}{range .env[?(@.name=="LINKERD2_PROXY_INBOUND_DEFAULT_POLICY")]}{.value}{end}{end}'; echo
  kubectl -n default delete pod sin-malla --ignore-not-found >/dev/null 2>&1
  # Pod en el namespace "default" (sin inyección de Linkerd): no tiene certificado de la malla
  kubectl -n default run sin-malla --restart=Never --image=curlimages/curl:8.11.1 \
    --annotations=linkerd.io/inject=disabled -- \
    curl -sS -m 8 -o /dev/null -w '%{http_code}' http://facturacion.logiandes.svc.cluster.local:8081/salud/detalle >/dev/null
  for _ in $(seq 1 30); do
    fase=$(kubectl -n default get pod sin-malla -o jsonpath='{.status.phase}' 2>/dev/null)
    [ "$fase" = "Succeeded" ] || [ "$fase" = "Failed" ] && break; sleep 2
  done
  salida=$(kubectl -n default logs sin-malla 2>&1 | tr -d '\r' | tr '\n' ' ')
  kubectl -n default delete pod sin-malla --ignore-not-found >/dev/null 2>&1
  echo "    Salida del pod sin malla: $salida"
  # Linkerd rechaza: cierra la conexión (TCP) o responde 403 desde el proxy (HTTP), nunca llega a la app
  if echo "$salida" | grep -qE 'reset|Empty reply|refused|timed out|\(52\)|\(56\)|\(7\)|\(28\)|^000|^403'; then esperar "Pod sin certificado -> facturación" rechazada rechazada
  else esperar "Pod sin certificado -> facturación" rechazada "$salida"; fi
  echo "    Registro del proxy de facturación:"
  $K logs deploy/facturacion -c linkerd-proxy --since=2m | grep -iE 'unauthorized|denied|forbidden|tls' | tail -3 | sed 's/^/      /'
fi

if corre 7; then
  titulo "7 · Identidad no autorizada: notificaciones -> facturación  ->  403 por política"
  PY='import urllib.request,sys
try:
    print(urllib.request.urlopen("http://facturacion.logiandes.svc.cluster.local:8081/salud/detalle",timeout=5).status)
except urllib.error.HTTPError as e:
    print(e.code)
except Exception as e:
    print("error", e)'
  c=$($K exec deploy/notificaciones -c notificaciones -- python -c "$PY" | tr -d '\r'); esperar "notificaciones -> facturación (no autorizada)" 403 "$c"
  c=$($K exec deploy/pedidos -c pedidos -- python -c "$PY" | tr -d '\r');             esperar "pedidos -> facturación (autorizada)" 200 "$c"
  echo "    Registro del proxy de facturación:"
  $K logs deploy/facturacion -c linkerd-proxy --since=1m | grep -iE 'unauthorized|denied|forbidden|403' | tail -3 | sed 's/^/      /'
fi

printf '\n\033[1;36m================ RESUMEN ================\033[0m\n'
printf '%s\n' "${RESUMEN[@]}"
echo "Registro completo: $LOG"
