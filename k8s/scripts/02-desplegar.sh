#!/usr/bin/env bash
# Despliega LogiAndes en Kubernetes, en orden y esperando a que cada pieza esté lista.
# Requisitos: 00-linkerd.sh y 01-secretos.sh ya ejecutados.
# Uso: ./k8s/scripts/02-desplegar.sh
set -euo pipefail
. "$(dirname "$0")/comun.sh"
K="kubectl -n $NS"

paso "1/8 Imagen de los servicios (Docker Desktop la comparte con su Kubernetes)"
docker build -t logiandes/servicios:pf5 "$RAIZ/services"
docker run --rm logiandes/servicios:pf5 python -m pruebas.prueba_trazas   # si falla, no se despliega nada

bash "$RAIZ/k8s/scripts/00b-linkerd-ha.sh"

paso "2/8 ConfigMaps a partir de los archivos del repositorio"
cm() { $K create configmap "$@" --dry-run=client -o yaml | kubectl apply -f -; }
cm rabbitmq-config        --from-file="$RAIZ/k8s/rabbitmq/rabbitmq.conf" --from-file="$RAIZ/messaging/rabbitmq/enabled_plugins"
cm rabbitmq-init-script   --from-file="$RAIZ/k8s/rabbitmq/inicializar.sh"
cm rabbitmq-definiciones  --from-file="$RAIZ/messaging/definiciones-topologia.json"
cm keycloak-realm         --from-file=logiandes-realm.json="$RAIZ/k8s/keycloak/realm-logiandes.json"
cm gateway-nginx          --from-file="$RAIZ/k8s/gateway/default.conf.template" \
                          --from-file="$RAIZ/k8s/gateway/REQUEST-900-EXCLUSION-RULES-BEFORE-CRS.conf"

paso "3/8 Conexión con la base de datos externa"
IP_BD=$(grep '^IP_BD_KIND=' "$RAIZ/data/.env" | cut -d= -f2 | tr -d '\r')
[ -n "$IP_BD" ] || { error "falta IP_BD_KIND en data/.env (make up)"; exit 1; }
sed "s/IP_BD\"/$IP_BD\"/" "$RAIZ/k8s/base/10-base-datos.yaml" | kubectl apply -f -

paso "4/8 RabbitMQ (3 nodos, uno tras otro: 3-6 minutos)"
kubectl apply -f "$RAIZ/k8s/base/20-rabbitmq.yaml"
$K rollout status statefulset/rabbitmq --timeout=900s
$K wait --for=condition=complete job/rabbitmq-init --timeout=300s
ok "topología y usuarios de RabbitMQ cargados"

paso "5/8 Keycloak (el primer arranque tarda 2-4 minutos)"
kubectl apply -f "$RAIZ/k8s/base/40-keycloak.yaml"
$K rollout status deployment/keycloak --timeout=600s

paso "6/8 Servicios de LogiAndes"
kubectl apply -f "$RAIZ/k8s/base/30-servicios.yaml"
for s in pedidos orquestador facturacion rastreo notificaciones; do
  $K rollout status deployment/$s --timeout=300s
done

paso "7/8 Borde (Nginx + ModSecurity + OWASP CRS)"
kubectl apply -f "$RAIZ/k8s/base/50-gateway.yaml"
$K rollout status deployment/gateway --timeout=300s

paso "8/8 Políticas de autorización por identidad (Linkerd)"
kubectl apply -f "$RAIZ/k8s/base/60-politicas-malla.yaml" -f "$RAIZ/k8s/base/70-disponibilidad.yaml"

paso "Estado"
$K get pods -o wide
ok "Despliegue completo. Siguiente: ./k8s/scripts/03-clientes-keycloak.sh"
