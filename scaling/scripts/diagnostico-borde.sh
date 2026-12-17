#!/usr/bin/env bash
# ¿En qué capa se cuelgan las conexiones nuevas? Abre 40 conexiones nuevas por cada camino (sin crear pedidos).
# Uso: ./scaling/scripts/diagnostico-borde.sh
set -uo pipefail
. "$(dirname "$0")/comun.sh"
OUT="$RESULTADOS/diagnostico-borde.txt"
printf '{"cliente":"diagnostico","origen":"Quito","destino":"Loja","peso_kg":1,"valor":1}' > "$SECRETOS/diag.json"
contar() { sort | uniq -c | sed 's/^/   /'; }
F='%{http_code} tcp=%{time_connect} tls=%{time_appconnect} total=%{time_total}\n'
{
  echo "### $(date)"
  echo "### A. PC -> puerto 443 -> Nginx -> API (POST sin token: se espera 401)"
  for _ in $(seq 1 40); do
    api -m 5 -o "$DESCARTE" -w "$F" -X POST -H "Content-Type: application/json" --data-binary "@$SECRETOS/diag.json" https://api.logiandes.local/api/pedidos 2>/dev/null
    sleep 0.1
  done > "$SECRETOS/a.txt"
  cut -d' ' -f1 "$SECRETOS/a.txt" | contar; echo "   ejemplos colgados:"; grep '^000' "$SECRETOS/a.txt" | head -4
  echo "### B. Dentro del Pod del gateway -> Nginx (127.0.0.1:8443) -> API"
  $K exec deploy/gateway -c gateway -- sh -c 'for i in $(seq 1 40); do curl -sk -m 5 -o /dev/null -w "%{http_code} total=%{time_total}\n" --resolve api.logiandes.local:8443:127.0.0.1 -X POST -H "Content-Type: application/json" -d "{\"cliente\":\"x\"}" https://api.logiandes.local:8443/api/pedidos; sleep 0.1; done' > "$SECRETOS/b.txt" 2>&1
  cut -d' ' -f1 "$SECRETOS/b.txt" | contar
  echo "### C. Dentro del Pod del gateway -> API directamente por la malla, sin Nginx"
  $K exec deploy/gateway -c gateway -- sh -c 'for i in $(seq 1 40); do curl -s -m 5 -o /dev/null -w "%{http_code} total=%{time_total}\n" -X POST -H "Content-Type: application/json" -d "{\"cliente\":\"x\"}" http://pedidos.logiandes.svc.cluster.local:8080/api/pedidos; done' > "$SECRETOS/c.txt" 2>&1
  cut -d' ' -f1 "$SECRETOS/c.txt" | contar
  echo "### D. Pods del gateway y contenedores del balanceador de Docker Desktop"
  $K get pods -l app=gateway -o wide; $K get svc gateway; $K get endpointslices -l kubernetes.io/service-name=gateway
  docker ps -a --format '{{.Names}} | {{.Image}} | {{.Status}} | {{.Ports}}' | head -12
  echo "### E. Procesos de Nginx y avisos recientes"
  $K exec deploy/gateway -c gateway -- sh -c 'nginx -v; nginx -T 2>/dev/null | grep -nE "worker_|http2|keepalive|reuseport|listen " ; ps aux 2>/dev/null | grep -c "nginx: worker"'
  $K logs deploy/gateway -c gateway --since=10m | grep -E '\[(error|warn|crit|alert)\]' | cut -c1-260 | tail -8
} > "$OUT" 2>&1
ok "Resultado en load/resultados/diagnostico-borde.txt"
