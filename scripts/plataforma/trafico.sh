#!/usr/bin/env bash
# Tráfico variado durante unos 2 minutos para ver vivo el tablero: pedidos válidos, uno cancelado por crédito,
# ataques que bloquea el WAF (403) y una ráfaga que corta el límite de tasa (429).   Uso: bash scripts/plataforma/trafico.sh
set -euo pipefail
. "$(dirname "$0")/comun.sh"
esperar_borde; cargar_clientes
T=$(obtener_token integracion-farmasur "$SECRETO_FARMASUR"); [ -n "$T" ] || { error "sin token"; exit 1; }
U=https://api.logiandes.local/api/pedidos
enviar() { api -m 15 -o "$DESCARTE" -w '%{http_code}\n' -X POST -H "Authorization: Bearer $T" -H "Content-Type: application/json" -d "$1" "$U" 2>/dev/null || true; }
paso "Pedidos válidos y algún ataque (90 s)"
FIN=$(( $(date +%s) + 90 )); n=0
while [ "$(date +%s)" -lt "$FIN" ]; do
  n=$((n + 1)); v=$(( 100 + n * 7 )); [ $((n % 15)) = 0 ] && v=50000      # supera el cupo: la SAGA compensa y cancela
  enviar "{\"cliente\":\"trafico-demo\",\"origen\":\"Quito\",\"destino\":\"Loja\",\"peso_kg\":80,\"valor\":$v}"
  if [ $((n % 6)) = 0 ]; then enviar "{\"cliente\":\"x' OR 1=1; DROP TABLE pedidos--\",\"origen\":\"a\",\"destino\":\"b\",\"peso_kg\":1,\"valor\":1}"; fi
done | sort | uniq -c
paso "Ráfaga de 120 consultas simultáneas"
for _ in $(seq 1 120); do api -m 15 -o "$DESCARTE.$RANDOM" -w '%{http_code}\n' -H "Authorization: Bearer $T" "$U" 2>/dev/null & done | sort | uniq -c
wait; rm -f "$DESCARTE".*
paso "¿Qué paneles del tablero tienen datos?"
sleep 15
while IFS='|' read -r nombre expr; do
  v=$(kubectl get --raw "$PROM/api/v1/query?query=$expr" < /dev/null 2>&1 | tr -d '\r') || true
  r=$(printf '%s' "$v" | grep -oE '"value":\[[^]]*\]' | sed -E 's/.*,"([^"]*)"\]/\1/' | head -8 | tr '\n' ' ' || true)
  echo "$nombre = ${r:-SIN DATOS}"
done < "$SECRETOS/consultas-tablero.txt" | tee "$EVID/tablero-valores.txt"
kubectl get --raw "$PROM/api/v1/rules" > "$SECRETOS/reglas.json"
kubectl get --raw "$PROM/api/v1/targets?state=active" > "$SECRETOS/objetivos.json"
kubectl top nodes | tee "$EVID/uso-nodos.txt"; kubectl get pods -A -o wide | grep -vE 'Running|Completed' || true
echo "FIN-TRAFICO"
