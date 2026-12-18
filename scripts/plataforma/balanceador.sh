#!/usr/bin/env bash
# Balanceador externo: hace en el PC el papel del ALB de AWS. Reparte entre los 3 nodos (NodePort 30443), revisa su
# salud cada 2 s y retira al que cae. El TLS termina en el gateway: aquí solo pasan bytes.   https://127.0.0.1:8443
set -euo pipefail
. "$(dirname "$0")/comun.sh"
paso "Balanceador externo del borde"
kubectl apply -f "$RAIZ/k8s/base/50-gateway.yaml"
$K rollout status deployment/gateway --timeout=300s
C="$SECRETOS/borde-lb.cfg"
{ cat <<'CFG'
global
    maxconn 2000
defaults
    mode tcp
    timeout connect 2s
    timeout client 60s
    timeout server 60s
    option redispatch
    retries 2
resolvers docker
    nameserver dns 127.0.0.11:53
    hold valid 10s
frontend borde
    bind *:8443
    bind *:443            # dentro de la red de contenedores: por aquí entra k6 en los experimentos
    default_backend nodos
backend nodos
    balance roundrobin
    default-server inter 2s fall 2 rise 2 check init-addr libc,none resolvers docker resolve-prefer ipv4 on-marked-down shutdown-sessions   # solo IPv4: así atienden los NodePort
CFG
  NODOS=$(kubectl get nodes -o jsonpath='{.items[*].metadata.name}')
  for n in $NODOS; do echo "    server $n $n:30443"; done
  # Grafana, solo visible en este equipo (127.0.0.1:3000)
  printf 'frontend grafana\n    bind *:3000\n    default_backend grafana\nbackend grafana\n'
  echo "    default-server inter 2s fall 2 rise 2 check init-addr libc,none resolvers docker resolve-prefer ipv4"
  for n in $NODOS; do echo "    server $n $n:30300"; done
} > "$C"
docker rm -f borde-lb borde-cliente >/dev/null 2>&1 || true
# Direcciones fijas y altas: con una automática, al reiniciar Docker podían ocupar la de un nodo e impedir que Kubernetes arrancara
RED=$(grep '^IP_BD_KIND=' "$RAIZ/data/.env" | cut -d= -f2 | tr -d '\r' | cut -d. -f1-3)
docker run -d --name borde-lb --restart unless-stopped --network kind --ip "$RED.101" -p 127.0.0.1:8443:8443 -p 127.0.0.1:3000:3000 \
  -v "$C:/usr/local/etc/haproxy/haproxy.cfg:ro" haproxy:3.0 >/dev/null
docker run -d --name borde-cliente --restart unless-stopped --network kind --ip "$RED.102" --entrypoint sleep \
  -v "$SECRETOS:/secretos" curlimages/curl:8.11.1 infinity >/dev/null
sleep 10
{ echo "## $(date)"
  echo "nodePort del servicio: $($K get svc gateway -o jsonpath='{.spec.ports[0].nodePort}')"
  for n in $(kubectl get nodes -o jsonpath='{.items[*].metadata.name}'); do
    ip=$(kubectl get node "$n" -o jsonpath='{.status.addresses[?(@.type=="InternalIP")].address}' | awk '{print $1}')
    echo "$n: nombre resuelve a $(docker exec borde-cliente getent ahosts "$n" < /dev/null 2>/dev/null | awk '{print $1}' | sort -u | tr '\n' ' ')"
    echo -n "  $ip:30443 -> "
    docker exec borde-cliente curl -sk -m 6 -o /dev/null -w '%{http_code} %{errormsg}\n' --connect-to "::$ip:30443" https://auth.logiandes.local/realms/logiandes < /dev/null || true
  done
  echo "balanceador:"; docker logs borde-lb 2>&1 | tail -6
  for b in 127.0.0.1:8443 127.0.0.1:443 contenedor; do
    echo -n "$b -> "; BORDE=$b; auth -m 8 -o "$DESCARTE" -w '%{http_code}\n' https://auth.logiandes.local/realms/logiandes 2>&1 || true
  done
  echo -n "puerto publicado de control (7000) -> "; curl -s -m 5 -o "$DESCARTE" -w '%{http_code}\n' http://127.0.0.1:7000/ || true
  tasklist 2>/dev/null | grep -iE 'wslrelay|docker|vpn|avast|kaspersky|eset|mcafee' || true
  netstat -ano | grep -E ':(443|8443) .*LISTEN' || true
} | tee "$SECRETOS/borde-caminos.txt"
