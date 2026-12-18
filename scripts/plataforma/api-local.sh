#!/usr/bin/env bash
# Asegura que kubectl llegue a Kubernetes. Tras reiniciar, el puerto que publica Docker Desktop puede quedar sin responder
# aunque el clúster esté sano; en ese caso se abre otro (127.0.0.1:6444) con un reenviador propio. No toca ~/.kube/config.
set -euo pipefail
. "$(dirname "$0")/comun.sh"
export KUBECONFIG=""; unset KUBECONFIG
responde() { [ "$(kubectl get --raw /readyz --request-timeout=8s 2>/dev/null)" = ok ]; }
for _ in 1 2 3; do
  if responde; then
    rm -f "$SECRETOS/kubeconfig"; docker rm -f api-lb >/dev/null 2>&1 || true
    ok "API de Kubernetes accesible por Docker Desktop"; exit 0
  fi
  sleep 3
done
paso "El puerto de Docker Desktop no responde: se abre uno propio"
docker exec desktop-control-plane sh -c 'curl -sk https://127.0.0.1:6443/readyz || true'; echo " <- estado visto desde dentro del nodo"
RED=$(docker network inspect kind --format '{{range .IPAM.Config}}{{.Subnet}} {{end}}' | tr ' ' '\n' | grep '\.' | head -1 | cut -d. -f1-3)
cat > "$SECRETOS/api-lb.cfg" <<'CFG'
defaults
    mode tcp
    timeout connect 3s
    timeout client 2h
    timeout server 2h
resolvers docker
    nameserver dns 127.0.0.11:53
    hold valid 10s
listen api
    bind *:6444
    server cp desktop-control-plane:6443 check inter 2s init-addr libc,none resolvers docker resolve-prefer ipv4
CFG
docker rm -f api-lb >/dev/null 2>&1 || true
docker run -d --name api-lb --restart unless-stopped --network kind --ip "$RED.103" -p 127.0.0.1:6444:6444 \
  -v "$SECRETOS/api-lb.cfg:/usr/local/etc/haproxy/haproxy.cfg:ro" haproxy:3.0 >/dev/null
kubectl config view --raw --minify --flatten --context=docker-desktop > "$SECRETOS/kubeconfig.nuevo"
C=$(kubectl --kubeconfig "$SECRETOS/kubeconfig.nuevo" config view -o jsonpath='{.clusters[0].name}')
kubectl --kubeconfig "$SECRETOS/kubeconfig.nuevo" config set-cluster "$C" --server=https://127.0.0.1:6444 >/dev/null
mv -f "$SECRETOS/kubeconfig.nuevo" "$SECRETOS/kubeconfig"
export KUBECONFIG="$SECRETOS/kubeconfig"
for _ in $(seq 1 20); do
  if responde; then ok "API de Kubernetes accesible por 127.0.0.1:6444"; kubectl get nodes -o wide; exit 0; fi
  sleep 3
done
error "tampoco responde por 127.0.0.1:6444"; docker logs api-lb 2>&1 | tail -5; kubectl get nodes 2>&1 | tail -2; exit 1
