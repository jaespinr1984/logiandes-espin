#!/usr/bin/env bash
# Experimento 1: cae un nodo de aplicación sin aviso.
# Hipótesis: con réplicas en otros nodos, la API se recupera sola en menos de 5 min (RTO de zona, Tarea 1) y no se pierde
# ningún pedido confirmado. El nodo se CONGELA (docker pause): deja de responder de golpe, sin despedirse, como un corte.
set -euo pipefail
. "$(dirname "$0")/comun.sh"
empezar 1-nodo 6m
PROMETHEUS=$(kubectl -n monitoreo get pod prometheus-kps-prometheus-0 -o jsonpath='{.spec.nodeName}')
NODO=""
for n in $($K get pods -l app=pedidos -o jsonpath='{.items[*].spec.nodeName}'); do   # con una réplica de la API; nunca el plano de control ni el que observa
  case "$n" in *control-plane*|"$PROMETHEUS") ;; *) NODO=$n;; esac
done
[ -n "$NODO" ] || NODO=$(kubectl get nodes -o name | cut -d/ -f2 | grep -v control-plane | grep -vx "$PROMETHEUS" | head -1)
$K get pods -o wide --field-selector "spec.nodeName=$NODO" | tee "$D/pods-en-el-nodo.txt"
trap 'docker unpause "$NODO" >/dev/null 2>&1 || true; kubectl uncordon "$NODO" >/dev/null 2>&1 || true' EXIT
marca fallo "Se congela $NODO"
if docker pause "$NODO"; then echo "pausa" > "$D/metodo.txt"
else echo "drain" > "$D/metodo.txt"; kubectl drain "$NODO" --ignore-daemonsets --delete-emptydir-data --force --timeout=120s || true; fi
for _ in 1 2 3 4 5 6; do sleep 25; date +%H:%M:%S; kubectl get nodes --no-headers; $K get pods -l 'app in (pedidos,gateway,keycloak,rabbitmq)' -o wide --no-headers; done | tee "$D/evolucion.txt"
docker unpause "$NODO" 2>/dev/null || true; kubectl uncordon "$NODO" || true
marca restaurado "$NODO vuelve"
kubectl wait --for=condition=Ready "node/$NODO" --timeout=180s
# El RabbitMQ congelado vuelve creyendo que sigue en el clúster: se reinicia para que se reincorpore limpio
R=$($K get pods -l app=rabbitmq -o wide --no-headers | awk -v n="$NODO" '$0 ~ n {print $1}' | head -1)
if [ -n "$R" ]; then $K delete pod "$R" --grace-period=20 --wait=false; fi
terminar
$K rollout status statefulset/rabbitmq --timeout=400s
$K exec rabbitmq-0 -c rabbitmq -- rabbitmqctl -q cluster_status 2>/dev/null | grep -A5 -iE 'Running Nodes|Partitions' | tee "$D/rabbitmq.txt" || true
