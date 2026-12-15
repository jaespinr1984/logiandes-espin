#!/bin/sh
# Job rabbitmq-init: espera los 3 nodos, carga la topología y crea los usuarios por servicio.
# Las contraseñas llegan como variables de entorno desde el Secret logiandes-secretos.
set -e
API=http://rabbitmq:15672/api
CRED="admin:${RABBITMQ_ADMIN_PASS}"

echo "Esperando 3 nodos en ejecución..."
until [ "$(curl -s -u "$CRED" "$API/nodes" | grep -o '"running":true' | wc -l)" -ge 3 ]; do sleep 5; done

echo "Cargando topología (exchanges, colas de quórum, bindings, políticas)..."
curl -sf -u "$CRED" -H "content-type: application/json" -X POST \
  --data @/definiciones/definiciones-topologia.json "$API/definitions"

curl -sf -u "$CRED" -H "content-type: application/json" -X PUT \
  -d '{"configure":".*","write":".*","read":".*"}' "$API/permissions/logiandes/admin"

# usuario | contraseña | write (exchanges donde publica) | read (su cola)
crear() {
  echo "Usuario $1"
  curl -sf -u "$CRED" -H "content-type: application/json" -X PUT \
    -d "{\"password\":\"$2\",\"tags\":\"\"}" "$API/users/$1"
  curl -sf -u "$CRED" -H "content-type: application/json" -X PUT \
    -d "{\"configure\":\"^\$\",\"write\":\"$3\",\"read\":\"$4\"}" "$API/permissions/logiandes/$1"
}
EV='logiandes\\.eventos'; CMD='logiandes\\.comandos'; RE='logiandes\\.reintentos'
crear pedidos        "$PASS_PEDIDOS"        "^($EV|$RE)\$"  '^(q\\.pedidos)$'
crear orquestador    "$PASS_ORQUESTADOR"    "^($CMD|$RE)\$" '^(q\\.orquestador)$'
crear facturacion    "$PASS_FACTURACION"    "^($EV|$RE)\$"  '^(q\\.facturacion)$'
crear rastreo        "$PASS_RASTREO"        "^($EV|$RE)\$"  '^(q\\.rastreo)$'
crear notificaciones "$PASS_NOTIFICACIONES" "^($RE)\$"      '^(q\\.notificaciones)$'
echo "RabbitMQ inicializado."
