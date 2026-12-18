#!/usr/bin/env bash
# Plano de control de Linkerd con 2 réplicas en nodos distintos (proyecto final). Con una sola, al perder su nodo los
# Pods reubicados nacerían sin proxy de la malla y las políticas mTLS los rechazarían.   Se puede repetir.
set -euo pipefail
. "$(dirname "$0")/comun.sh"
for d in destination identity proxy-injector; do
  kubectl -n linkerd patch deployment "linkerd-$d" --type=strategic -p "{\"spec\":{\"replicas\":2,\"template\":{\"spec\":{\"topologySpreadConstraints\":[{\"maxSkew\":1,\"topologyKey\":\"kubernetes.io/hostname\",\"whenUnsatisfiable\":\"DoNotSchedule\",\"labelSelector\":{\"matchLabels\":{\"linkerd.io/control-plane-component\":\"$d\"}}}]}}}}"
done
for d in destination identity proxy-injector; do kubectl -n linkerd rollout status "deployment/linkerd-$d" --timeout=240s; done
