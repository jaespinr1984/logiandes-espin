#!/usr/bin/env bash
# Los tres experimentos, uno tras otro (unos 30 min).   Uso: make chaos   o   bash chaos/todo.sh [1 2 3]
set -uo pipefail
. "$(dirname "$0")/comun.sh"
exec > >(tee "$SECRETOS/pf-caos.log") 2>&1
trap 'limite_borde normal' EXIT
limite_borde prueba || exit 1
E=0
for x in ${*:-1 2 3}; do bash "$RAIZ"/chaos/0"$x"-*.sh || { error "experimento $x"; E=1; }; done
paso "Resumen"; for f in "$EVID"/caos/*/resultado.txt; do echo "--- $f"; cat "$f"; done
[ $E = 0 ] && echo "FIN-CAOS-OK $(date)" || echo "FIN-CAOS-ERROR $(date)"
