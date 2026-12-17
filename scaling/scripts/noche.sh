#!/usr/bin/env bash
# Ejecuta todo.sh sin supervisión: si un paso falla, espera 5 min y continúa desde ese paso (máx. 20 intentos).
# Uso: ./scaling/scripts/noche.sh       Para detenerlo: Ctrl + C
trap 'echo; echo "Detenido."; exit 130' INT
cd "$(dirname "$0")/../.." || exit 1
for i in $(seq 1 20); do
  echo "######## Intento $i · $(date)"
  if bash scaling/scripts/todo.sh; then echo "######## TODO TERMINADO · $(date)"; exit 0; fi
  echo "######## Falló; nuevo intento en 5 min (continúa desde el paso pendiente)"
  sleep 300
done
echo "######## No se completó tras 20 intentos: revisa load/resultados/ejecucion.log"; exit 1
