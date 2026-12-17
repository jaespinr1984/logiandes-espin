#!/usr/bin/env bash
# Por qué no responde https://localhost:443. Solo lectura.   Uso: bash scripts/diagnostico-borde.sh
. "$(dirname "$0")/plataforma/comun.sh"
exec > >(tee "$SECRETOS/diagnostico-borde.txt") 2>&1
echo "## $(date)"; kubectl get nodes -o wide --show-labels
echo "## Servicio"; $K get svc gateway -o yaml; $K describe svc gateway | tail -15
echo "## Pods y puntos de conexión"; $K get pods -l app=gateway -o wide; $K get endpointslices -l kubernetes.io/service-name=gateway -o wide
$K logs -l app=gateway -c gateway --tail=8
echo "## Contenedores"; docker ps -a --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'
echo "## Red kind"; docker network inspect kind --format '{{range .Containers}}{{.Name}} {{.IPv4Address}}{{println}}{{end}}'
echo "## Puerto 443 en Windows"; netstat -ano | grep -E ':443 .*LISTEN' 
echo "## curl localhost"; auth -v -m 8 -o "$DESCARTE" -w 'codigo=%{http_code}\n' https://auth.logiandes.local/realms/logiandes 2>&1 | grep -v '^[{}]' | tail -15
IP=$($K get svc gateway -o jsonpath='{.status.loadBalancer.ingress[0].ip}'); NP=$($K get svc gateway -o jsonpath='{.spec.ports[0].nodePort}')
echo "## Desde la red de contenedores (LB=$IP nodePort=$NP)"
probar() { echo -n "$1 $2:$3 -> "; docker run --rm --network "$1" curlimages/curl:8.11.1 -sk -m 6 -o /dev/null -w '%{http_code} %{errormsg}\n' --connect-to "::$2:$3" https://auth.logiandes.local/realms/logiandes < /dev/null; }
[ -z "$IP" ] || { probar host "$IP" 443; probar kind "$IP" 443; }
probar host 127.0.0.1 443
for n in $(kubectl get nodes -o jsonpath='{.items[*].status.addresses[?(@.type=="InternalIP")].address}'); do probar kind "$n" "$NP"; done
echo "## Componentes de Docker Desktop"; kubectl get pods -A -o wide | grep -v '^logiandes '
for c in $(docker ps -a --format '{{.Names}}' | grep -iE 'ccm|cloud-provider|envoy|lb'); do echo "--- $c"; docker logs --tail 30 "$c"; done
echo "FIN-DIAGNOSTICO"
