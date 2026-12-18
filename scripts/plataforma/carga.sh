#!/usr/bin/env bash
# Prueba de carga final: de la demanda media (5 solicitudes/s, Tarea 1) al pico de 3x (15/s) y vuelta, con los HPA y KEDA.
# Unos 25 min. Resultados en load/resultados/rampa-ajustada.   Uso: make load
set -uo pipefail
export BASE="${BASE:-5}"            # antes de cargar comun.sh, que por defecto pondría 8
. "$(dirname "$0")/comun.sh"
exec > >(tee "$SECRETOS/pf-carga.log") 2>&1
# Estado de Windows cada 30 s: si al equipo le falta memoria o el procesador baja de velocidad, la prueba no mide la arquitectura
windows() { powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$RAIZ/scripts/plataforma/windows.ps1" < /dev/null 2>&1 | tr -d '\r'; }
powercfg.exe /getactivescheme 2>/dev/null | tr -d '\r' || true
echo "Windows al empezar: $(windows)"
( while sleep 30; do windows; done > "$EVID/windows-carga.txt" ) & VIGIA=$!
trap 'kill $VIGIA 2>/dev/null' EXIT
bash "$RAIZ/scaling/scripts/08-prueba.sh" "${1:-rampa}" ajustada; C=$?
kubectl get --raw "$PROM/api/v1/rules" > "$SECRETOS/reglas.json"
kubectl -n monitoreo logs deploy/guardia --tail=50 | tee "$EVID/avisos-carga.txt"
[ $C = 0 ] && echo "FIN-CARGA-OK $(date)" || echo "FIN-CARGA-ERROR código $C $(date)"
