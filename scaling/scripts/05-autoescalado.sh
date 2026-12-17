#!/usr/bin/env bash
# Pasos 2 y 3: aplica el HPA y los ScaledObjects.   Uso: ./scaling/scripts/05-autoescalado.sh inicial|ajustada
set -euo pipefail
. "$(dirname "$0")/comun.sh"
V="${1:?indica: inicial | ajustada}"
[ -d "$RAIZ/scaling/$V" ] || { error "no existe scaling/$V"; exit 1; }
kubectl apply -f "$RAIZ/scaling/keda-autenticacion.yaml"
kubectl apply -f "$RAIZ/scaling/$V/hpa-pedidos.yaml" -f "$RAIZ/scaling/$V/scaledobjects.yaml"
$K wait --for=condition=Ready scaledobject --all --timeout=120s
ok "configuración $V aplicada"
