#!/usr/bin/env bash
# Cambia el modo del WAF:  ./k8s/pruebas/waf-modo.sh DetectionOnly   |   ./k8s/pruebas/waf-modo.sh On
set -euo pipefail
. "$(dirname "$0")/../scripts/comun.sh"
MODO="${1:?Uso: waf-modo.sh DetectionOnly|On}"
kubectl -n "$NS" set env deployment/gateway MODSEC_RULE_ENGINE="$MODO"
kubectl -n "$NS" rollout status deployment/gateway --timeout=180s
echo -n "    Modo activo: "
kubectl -n "$NS" exec deploy/gateway -c gateway -- sh -c 'grep -rh "^SecRuleEngine" /etc/modsecurity.d/ 2>/dev/null | head -1'
