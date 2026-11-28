#!/usr/bin/env bash
set -euo pipefail
LB="${1:?Uso: $0 http://DNS-DEL-ALB}"
OUT="${2:-evidencia-failover.log}"
while true; do
  ts=$(date -u +%FT%TZ)
  health=$(curl -sS -m 2 -w ' code=%{http_code} time=%{time_total}' "$LB/healthz" 2>&1 || true)
  node=$(curl -sS -m 2 "$LB/" 2>/dev/null | grep -oE 'node-[0-9]+' || echo 'sin-respuesta')
  printf '%s %s node=%s\n' "$ts" "$health" "$node" | tee -a "$OUT"
  sleep 1
done
