#!/usr/bin/env bash
# Resume un log del monitor: total, fallidas y reparto por nodo.
# Uso: ./scripts/resumen-failover.sh evidencias/failover-XXXX.log
f="${1:?Indica el archivo de log}"
total=$(wc -l < "$f")
fallidas=$(awk '$2 !~ /^200$/' "$f" | wc -l)
echo "Solicitudes totales : $total"
echo "Solicitudes fallidas: $fallidas"
echo "Reparto por nodo:"; awk '{print $4}' "$f" | sort | uniq -c
echo "Primera y última falla:"; awk '$2 !~ /^200$/' "$f" | sed -n '1p;$p'
