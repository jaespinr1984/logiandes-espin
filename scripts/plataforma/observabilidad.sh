#!/usr/bin/env bash
# Loki (registros), Tempo (trazas), recolector OpenTelemetry, alertas y tablero del SLO.  Se puede repetir.
set -euo pipefail
. "$(dirname "$0")/comun.sh"
M="kubectl -n monitoreo"
paso "1/3 Loki, Tempo y recolector OpenTelemetry"
kubectl apply -f "$RAIZ/observability/loki.yaml" -f "$RAIZ/observability/tempo.yaml" -f "$RAIZ/observability/otel-collector.yaml" -f "$RAIZ/observability/guardia.yaml"
$M rollout status statefulset/loki --timeout=420s
$M rollout status statefulset/tempo --timeout=420s
$M rollout status daemonset/otel-collector --timeout=420s
paso "2/3 Métricas del borde y alertas"
kubectl apply -f "$RAIZ/observability/monitores.yaml" -f "$RAIZ/observability/alertas.yaml"
paso "3/3 Tablero"
$M create configmap tablero-slo --from-file="$RAIZ/observability/tableros/logiandes-slo.json" --dry-run=client -o yaml \
  | kubectl label --local -f - grafana_dashboard=1 -o yaml | kubectl apply -f -
ok "Observabilidad lista: http://127.0.0.1:3000/d/logiandes-slo  (usuario admin; clave en .secretos/grafana.env)"
