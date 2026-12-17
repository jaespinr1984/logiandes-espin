#!/usr/bin/env bash
# Paso 4: ejecuta un perfil de k6 y guarda sus métricas.
# Uso: ./scaling/scripts/08-prueba.sh rampa|pico|sostenida inicial|ajustada
set -euo pipefail
. "$(dirname "$0")/comun.sh"
PERFIL="${1:?perfil: rampa | pico | sostenida}"; CONF="${2:?configuración: inicial | ajustada}"
D="$RESULTADOS/$PERFIL-$CONF"; mkdir -p "$D"
paso "Perfil $PERFIL con la configuración $CONF (BASE=$BASE solicitudes/s)"
bash "$RAIZ/scaling/scripts/05-autoescalado.sh" "$CONF" >/dev/null
trap 'limite_borde normal' EXIT
limite_borde prueba
esperar_reposo
INI=$(date +%s); correr_k6 "$PERFIL" "$D"; FIN=$(date +%s)
echo "    Carga terminada; se sigue registrando el drenaje de las colas y la bajada de réplicas"
esperar_reposo
ULT=$(date +%s)
printf '{"perfil":"%s","configuracion":"%s","base":%s,"inicio":%s,"fin_carga":%s,"fin":%s}\n' \
  "$PERFIL" "$CONF" "$BASE" "$INI" "$FIN" "$ULT" > "$D/meta.json"
exportar_prometheus "$INI" "$ULT" "$D"
$K get events --sort-by=.lastTimestamp > "$D/eventos.txt" 2>&1 || true
python_ load/analisis/analizar.py "load/resultados/$PERFIL-$CONF"
ok "resultados en load/resultados/$PERFIL-$CONF"
