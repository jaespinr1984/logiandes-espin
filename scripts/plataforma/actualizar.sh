#!/usr/bin/env bash
# Aplica los cambios del repositorio sobre la plataforma ya creada (sin borrar datos).   Uso: bash scripts/plataforma/actualizar.sh
set -euo pipefail
. "$(dirname "$0")/comun.sh"
[ -f "$PASOS" ] || { error "no hay plataforma: usa up.sh"; exit 1; }
# Se repiten: esquema y respaldo, servicios y borde, monitoreo, observabilidad y prueba de humo
sed -i -E '/^(05|08|10|13|14) /d' "$PASOS" "$TIEMPOS"
exec bash "$RAIZ/scripts/plataforma/up.sh"
