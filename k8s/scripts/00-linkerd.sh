#!/usr/bin/env bash
# Paso 2 (preparación): instala la CLI de Linkerd, las CRD de Gateway API y el plano de control.
# Uso: ./k8s/scripts/00-linkerd.sh
set -euo pipefail
. "$(dirname "$0")/comun.sh"

paso "1/5 CLI de Linkerd"
if ! command -v linkerd >/dev/null 2>&1; then
  curl --proto '=https' --tlsv1.2 -sSfL https://run.linkerd.io/install-edge | sh
fi
linkerd version --client

paso "2/5 Gateway API CRDs (requisito de Linkerd)"
kubectl apply --server-side -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.2.1/standard-install.yaml

paso "3/5 Verificación previa"
linkerd check --pre

paso "4/5 Instalando Linkerd (CRDs + plano de control, proxies como native sidecar)"
linkerd install --crds | kubectl apply -f -
linkerd install --set proxy.nativeSidecar=true | kubectl apply -f -

paso "5/5 Comprobación final"
linkerd check
ok "Linkerd instalado"
