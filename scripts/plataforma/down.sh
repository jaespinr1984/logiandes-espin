#!/usr/bin/env bash
# Destruye la plataforma: espacios de Kubernetes, contenedores y volúmenes del proyecto final.
# No toca los volúmenes de las Tareas 3, 4 y 5. Los secretos locales (.secretos/) se conservan.
# Uso: make down
set -euo pipefail
. "$(dirname "$0")/comun.sh"
if [ "${CONFIRMAR:-}" != si ]; then
  read -r -p "Se borrarán la plataforma y sus datos (pedidos y respaldos). Escribe 'si' para continuar: " r
  [ "$r" = si ] || { echo "Cancelado"; exit 1; }
fi
# Las APIs de métricas (Adapter y KEDA) desaparecen con sus Pods y, si siguen registradas, bloquean el borrado de los espacios
kubectl delete apiservice v1beta1.custom.metrics.k8s.io v1beta1.external.metrics.k8s.io --ignore-not-found --timeout=60s || true
kubectl delete ns logiandes keda monitoreo --ignore-not-found --wait=false || true
if kubectl get ns linkerd >/dev/null 2>&1; then linkerd uninstall | kubectl delete --wait=false -f - || true; fi
# Si el clúster se va a recrear (Reset cluster), no hace falta esperar a que termine de borrar
docker rm -f borde-lb borde-cliente api-lb 2>/dev/null || true
(cd "$RAIZ/storage" && docker compose down -v) || true
(cd "$RAIZ/data" && docker compose --profile pitr down -v) || true
# Pertenecen a los volúmenes borrados: si se conservaran, Vault y la base nuevos no los aceptarían
rm -f "$SECRETOS/borde" "$RAIZ/storage/secretos/vault-init.txt" "$RAIZ/storage/secretos/kes.env" "$RAIZ/storage/ca-publica/ca.crt" \
  "$SECRETOS/bd-ca.crt" "$PASOS" "$TIEMPOS"
ok "Plataforma destruida"
