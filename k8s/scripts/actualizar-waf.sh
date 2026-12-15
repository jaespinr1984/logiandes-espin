#!/usr/bin/env bash
# Recarga la configuración del borde (default.conf.template y exclusiones del CRS) sin cambiar el
# modo actual (DetectionOnly / On) ni el nivel de paranoia.
# Uso: ./k8s/scripts/actualizar-waf.sh
set -euo pipefail
. "$(dirname "$0")/comun.sh"
kubectl -n "$NS" create configmap gateway-nginx \
  --from-file="$RAIZ/k8s/gateway/default.conf.template" \
  --from-file="$RAIZ/k8s/gateway/REQUEST-900-EXCLUSION-RULES-BEFORE-CRS.conf" \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl -n "$NS" rollout restart deployment/gateway
kubectl -n "$NS" rollout status deployment/gateway --timeout=180s
echo -n "    Configuración activa: "
kubectl -n "$NS" get deploy gateway -o jsonpath='{range .spec.template.spec.containers[0].env[*]}{.name}={.value} {end}' \
  | tr ' ' '\n' | grep -E 'MODSEC_RULE_ENGINE|BLOCKING_PARANOIA' | tr '\n' ' '; echo
ok "WAF recargado"
