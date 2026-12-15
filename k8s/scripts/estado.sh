#!/usr/bin/env bash
# Muestra el estado del despliegue: pods (2/2 = contenedor + proxy de Linkerd), servicios y malla.
# Uso: ./k8s/scripts/estado.sh
. "$(dirname "$0")/comun.sh"
paso "Pods en $NS (la columna READY 2/2 indica que el proxy de la malla está inyectado)"
kubectl -n "$NS" get pods -o wide
paso "Servicios"
kubectl -n "$NS" get svc
paso "Malla: proxies y mTLS"
linkerd check --proxy -n "$NS" 2>/dev/null | tail -5 || true
