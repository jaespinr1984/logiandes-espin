#!/usr/bin/env bash
# Evidencia de que las métricas llegan al HPA y a KEDA.   Uso: ./scaling/scripts/06-verificar.sh
set -uo pipefail
. "$(dirname "$0")/comun.sh"
# El HPA tarda hasta 1 min en leer sus primeras métricas
for _ in $(seq 1 24); do $K get hpa --no-headers | grep -q unknown || break; sleep 5; done
{
  echo "### kubectl top pods"; kubectl top pods -n "$NS" --containers
  echo; echo "### Métrica personalizada: http_requests_per_second por Pod (Prometheus Adapter)"
  for _ in $(seq 1 24); do
    M=$(kubectl get --raw "/apis/custom.metrics.k8s.io/v1beta1/namespaces/$NS/pods/*/http_requests_per_second" 2>&1)
    echo "$M" | grep -q '"value"' && break; sleep 5
  done
  echo "$M"
  echo; echo "### API de métricas registradas"; kubectl get apiservices | grep -E 'metrics'
  echo; echo "### HPA (el de pedidos y los que crea KEDA)"; $K get hpa
  echo; $K describe hpa api-pedidos
  echo; echo "### ScaledObjects y TriggerAuthentication"; $K get scaledobject,triggerauthentication
  echo; echo "### El Secret existe y los manifiestos no contienen credenciales"
  $K get secret keda-rabbitmq; grep -rnE 'amqps?://[^ ]*:[^ ]*@|http://[^ ]*:[^ ]*@' "$RAIZ/scaling" || echo "sin credenciales en scaling/"
} 2>&1 | tee "$RESULTADOS/verificacion.txt"
if grep -q '"value"' "$RESULTADOS/verificacion.txt"; then ok "métricas verificadas"; else error "la métrica personalizada no llega: revisa verificacion.txt"; exit 1; fi
