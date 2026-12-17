#!/usr/bin/env bash
# Genera TODAS las credenciales del entorno (contraseñas aleatorias, CA y certificados) en .secretos/
# (carpeta ignorada por Git) y las carga en Kubernetes como Secrets. Ningún secreto va al repositorio.
# Uso: ./k8s/scripts/01-secretos.sh      (si ya existen, se reutilizan)
set -euo pipefail
. "$(dirname "$0")/comun.sh"
mkdir -p "$SECRETOS"

aleatorio() { head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n'; }

paso "1/3 Contraseñas aleatorias"
if [ ! -f "$SECRETOS/credenciales.env" ]; then
  {
    echo "POSTGRES_PASSWORD=$(aleatorio)"
    echo "KEYCLOAK_DB_PASSWORD=$(aleatorio)"
    echo "KEYCLOAK_ADMIN_PASSWORD=$(aleatorio)"
    echo "RABBITMQ_COOKIE=$(aleatorio)"
    echo "RABBITMQ_ADMIN_PASS=$(aleatorio)"
    for s in PEDIDOS ORQUESTADOR FACTURACION RASTREO NOTIFICACIONES; do echo "PASS_$s=$(aleatorio)"; done
  } > "$SECRETOS/credenciales.env"
  ok "credenciales nuevas en .secretos/credenciales.env"
else
  ok "se reutilizan las credenciales existentes"
fi
# shellcheck disable=SC1091
. "$SECRETOS/credenciales.env"

paso "2/3 CA y certificados TLS (RabbitMQ y borde)"
if [ ! -f "$SECRETOS/gateway.crt" ]; then
  docker run --rm -v "$(ruta_docker "$SECRETOS"):/out" -v "$(ruta_docker "$RAIZ/k8s/scripts"):/scripts:ro" \
    alpine:3.20 sh /scripts/certificados.sh
fi
ok "certificados en .secretos/ (ca.crt, rabbitmq.crt, gateway.crt)"

paso "3/3 Secrets de Kubernetes"
kubectl apply -f "$RAIZ/k8s/base/00-namespace.yaml"
# kubectl no permite mezclar --from-env-file con --from-literal: se arma un solo archivo
{ cat "$SECRETOS/credenciales.env"
  echo "DB_DSN=postgresql://logiandes:${POSTGRES_PASSWORD}@postgres.logiandes.svc.cluster.local:5432/logiandes?sslmode=verify-full&sslrootcert=/tls/bd-ca.crt&connect_timeout=5"
} > "$SECRETOS/secret-logiandes.env"
kubectl -n "$NS" create secret generic logiandes-secretos \
  --from-env-file="$SECRETOS/secret-logiandes.env" \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl -n "$NS" create secret generic rabbitmq-tls \
  --from-file=ca.crt="$SECRETOS/ca.crt" --from-file=tls.crt="$SECRETOS/rabbitmq.crt" --from-file=tls.key="$SECRETOS/rabbitmq.key" \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl -n "$NS" create secret tls gateway-tls \
  --cert="$SECRETOS/gateway.crt" --key="$SECRETOS/gateway.key" \
  --dry-run=client -o yaml | kubectl apply -f -
[ -s "$SECRETOS/bd-ca.crt" ] || { error "falta .secretos/bd-ca.crt: levanta antes la capa de datos (make up)"; exit 1; }
kubectl -n "$NS" create secret generic bd-ca --from-file=ca.crt="$SECRETOS/bd-ca.crt" --dry-run=client -o yaml | kubectl apply -f -
ok "Secrets creados: bd-ca, logiandes-secretos, rabbitmq-tls, gateway-tls"
