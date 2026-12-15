#!/usr/bin/env bash
# Resume qué reglas del OWASP CRS se dispararon (id, mensaje, dato y campo) en los últimos minutos.
# Uso: ./k8s/pruebas/waf-hallazgos.sh [minutos]   (por defecto 10)
. "$(dirname "$0")/../scripts/comun.sh"
MIN="${1:-10}"
LOG=$(kubectl -n "$NS" logs deploy/gateway -c gateway --since="${MIN}m" 2>/dev/null)

echo "Reglas disparadas en los últimos $MIN minutos (veces · id):"
echo "$LOG" | grep -oE '"ruleId":"[0-9]+"' | grep -oE '[0-9]+' | sort | uniq -c | sort -rn | sed 's/^/    /'
echo
echo "Detalle (id | mensaje | dato y campo donde se encontró):"
echo "$LOG" | grep -oE '\{"message":"[^"]*","details":\{[^}]*\}' \
  | sed -E 's/.*"message":"([^"]*)".*"ruleId":"([0-9]+)".*"data":"([^"]*)".*/    \2 | \1 | \3/' \
  | sort | uniq -c | sort -rn | head -25
echo
echo "Solicitudes afectadas (método y URI):"
echo "$LOG" | grep '"ruleId"' | grep -oE '"method":"[A-Z]+","http_version":[^,]*,"uri":"[^"]*"' \
  | sed -E 's/"method":"([A-Z]+)".*"uri":"([^"]*)"/    \1 \2/' | sort | uniq -c | sort -rn | head -10
echo
echo "(Las reglas 2000xx son del motor de ModSecurity, p. ej. 200002 = cuerpo de la solicitud mal formado;"
echo " las 9xxxxx son del OWASP CRS: 920 protocolo, 930 LFI, 932 RCE, 941 XSS, 942 SQLi, 949 bloqueo por puntaje.)"
