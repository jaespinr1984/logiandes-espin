#!/usr/bin/env bash
# Tras corregir un defecto detectado por las pruebas: guarda los datos anteriores, despliega y repite mediciones.
#   1.ª vez (antes-del-pool): el pool de psycopg2 abría una conexión por transacción (services/comun/bd.py).
#   2.ª vez (antes-ajuste-carga): sondas costosas de RabbitMQ, objetivo por Pod y carga base.
set -euo pipefail
. "$(dirname "$0")/comun.sh"
S="$RAIZ/scaling/scripts"; HECHO="$SECRETOS/t7-pasos.txt"; A="$RESULTADOS/$(cut -d" " -f2 "$SECRETOS/t7-correccion")"
if grep -q fase1 "$SECRETOS/t7-correccion"; then
  paso "Corrección: se guardan los datos anteriores en $A y se repiten las mediciones"
  mkdir -p "$A"
  for d in dimensionamiento rampa-inicial pico-inicial arranque-frio-inicial; do
    if [ -d "$RESULTADOS/$d" ]; then cp -r "$RESULTADOS/$d" "$A/"; fi
  done
  grep -vE '^0[24-8]-' "$HECHO" > "$SECRETOS/t7-pasos.tmp" || true
  cat "$SECRETOS/t7-pasos.tmp" > "$HECHO"
  echo "fase2 $(basename "$A")" > "$SECRETOS/t7-correccion"
fi
hacer() {
  if grep -qxF "$*" "$HECHO"; then return; fi
  bash "$S/$1" "${@:2}"; echo "$*" >> "$HECHO"
}
hacer 02-servicios.sh
hacer 04-dimensionar.sh
hacer 05-autoescalado.sh inicial
hacer 06-verificar.sh
rm -f "$SECRETOS/t7-correccion"          # desde aquí 08-prueba.sh ya no vuelve a llamar a este script
hacer 07-arranque-frio.sh inicial
hacer 08-prueba.sh rampa inicial
hacer 08-prueba.sh pico inicial
