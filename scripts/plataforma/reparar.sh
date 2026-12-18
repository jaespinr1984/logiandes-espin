#!/usr/bin/env bash
# Tras un reinicio con el plano de control saturado, algunos Pods quedan con el proxy de la malla sin identidad y no pueden
# conectarse a RabbitMQ (SSLEOFError). Comprueba Linkerd y recrea los servicios de LogiAndes. No borra datos.
set -uo pipefail
. "$(dirname "$0")/comun.sh"
exec > >(tee "$SECRETOS/reparar.log") 2>&1
paso "1/3 Plano de control"
kubectl get --raw /readyz; echo
kubectl -n linkerd rollout status deploy/linkerd-identity --timeout=180s
kubectl -n linkerd rollout status deploy/linkerd-destination --timeout=180s
kubectl -n linkerd rollout status deploy/linkerd-proxy-injector --timeout=180s
linkerd check --proxy -n logiandes 2>&1 | grep -E '×|‼|Status check results' | head -15
paso "2/3 Servicios recreados con proxies nuevos"
$K rollout restart deployment/pedidos deployment/orquestador deployment/facturacion deployment/rastreo deployment/notificaciones
for d in pedidos orquestador rastreo; do $K rollout status deployment/$d --timeout=300s; done
paso "3/3 Prueba de humo"
bash "$RAIZ/scripts/plataforma/test.sh" && echo "FIN-REPARAR-OK" || { $K logs -l app=facturacion -c facturacion --tail=5 | cut -c1-250; echo "FIN-REPARAR-ERROR"; }
