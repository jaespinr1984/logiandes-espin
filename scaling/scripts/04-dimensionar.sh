#!/usr/bin/env bash
# Paso 1: mide el consumo con carga MODERADA y réplicas fijas (sin autoescalado), calcula los requests
# y los escribe en k8s/base/30-servicios.yaml (líneas "# dimensionado:"). Luego redespliega.
# Uso: ./scaling/scripts/04-dimensionar.sh      (~9 minutos)
set -euo pipefail
. "$(dirname "$0")/comun.sh"
D="$RESULTADOS/dimensionamiento"; mkdir -p "$D"
paso "1/4 Réplicas fijas: pedidos=2 (mínimo N+1) y 1 por consumidor; sin autoescaladores"
$K delete hpa api-pedidos --ignore-not-found
$K delete scaledobject --all --ignore-not-found
$K scale deployment/pedidos --replicas=2
$K scale deployment/orquestador deployment/facturacion deployment/rastreo deployment/notificaciones --replicas=1
for s in pedidos orquestador facturacion rastreo notificaciones; do $K rollout status deployment/$s --timeout=180s; done
paso "2/4 Carga moderada: $BASE solicitudes/s durante 6 min"
trap 'limite_borde normal' EXIT
limite_borde prueba
esperar_colas
INI=$(date +%s); correr_k6 moderada "$D"; FIN=$(date +%s)
kubectl top pods -n "$NS" --containers | tee "$D/kubectl-top.txt"
paso "3/4 Consumo medido y requests calculados"
exportar_prometheus $((INI + 120)) "$FIN" "$D"         # descarta los 2 primeros minutos (calentamiento)
python_ load/analisis/dimensionar.py
paso "4/4 Aplicando los nuevos requests"
kubectl apply -f "$RAIZ/k8s/base/30-servicios.yaml" >/dev/null
for s in pedidos orquestador facturacion rastreo notificaciones; do $K rollout status deployment/$s --timeout=300s; done
ok "Detalle en load/resultados/dimensionamiento/"
