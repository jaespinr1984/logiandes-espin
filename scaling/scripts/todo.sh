#!/usr/bin/env bash
# Ejecuta la Tarea 7 completa (~2 h 30 min). Si se interrumpe, continúa desde el último paso terminado.
# Uso: ./scaling/scripts/todo.sh            (./scaling/scripts/todo.sh de-nuevo  para empezar otra vez)
set -euo pipefail
. "$(dirname "$0")/comun.sh"
S="$RAIZ/scaling/scripts"; HECHO="$SECRETOS/t7-pasos.txt"
[ "${1:-}" = de-nuevo ] && rm -f "$HECHO"
touch "$HECHO"
mkdir -p "$RESULTADOS"
# Todo lo que se ve en pantalla queda también en load/resultados/ejecucion.log (fuera de Git)
exec > >(tee -a "$RESULTADOS/ejecucion.log") 2>&1
trap 'c=$?; if [ $c = 0 ]; then echo "FIN-OK $(date)"; else echo "FIN-ERROR código $c $(date)"; fi; sleep 1' EXIT

paso "Revisión previa · $(date)"
docker info --format 'Docker: {{.NCPU}} CPU, {{.MemTotal}} bytes de memoria' || { error "Docker Desktop no responde: ábrelo y espera a que esté en verde"; exit 1; }
echo -n "Esperando a Kubernetes (máx. 10 min)"
LISTO=""
for _ in $(seq 1 60); do
  # Sin contexto activo, usa el de Docker Desktop en cuanto exista
  kubectl config current-context >/dev/null 2>&1 || kubectl config use-context docker-desktop >/dev/null 2>&1 || true
  if kubectl get nodes 2>/dev/null | grep -q ' Ready'; then LISTO=si; echo " listo"; break; fi
  echo -n "."; sleep 10
done
[ -n "$LISTO" ] || { echo; kubectl config get-contexts || true; error "Kubernetes no responde: actívalo en Docker Desktop (Settings > Kubernetes > Enable Kubernetes)"; exit 1; }
echo "Contexto: $(kubectl config current-context)"; kubectl get nodes -o wide
DESPLEGADO=$($K get statefulset postgres --ignore-not-found -o name)      # si la consulta falla, se detiene aquí
if [ -z "$DESPLEGADO" ] || [ -f "$SECRETOS/t6-en-curso" ]; then
  paso "Despliegue de la Tarea 6 en el clúster nuevo"
  [ -n "$DESPLEGADO" ] || { rm -f "$HECHO"; touch "$HECHO"; }      # clúster nuevo: nada de lo anterior vale
  touch "$SECRETOS/t6-en-curso"
  for t in 00-linkerd 01-secretos 02-desplegar 03-clientes-keycloak; do
    if grep -qxF "t6 $t" "$HECHO"; then ok "ya hecho: $t"; continue; fi
    bash "$RAIZ/k8s/scripts/$t.sh"
    echo "t6 $t" >> "$HECHO"
  done
  rm -f "$SECRETOS/t6-en-curso"
fi
$K get pods
for s in postgres rabbitmq; do $K rollout status statefulset/$s --timeout=300s; done
for s in keycloak gateway; do $K rollout status deployment/$s --timeout=300s; done
hacer() {
  if grep -qxF "$*" "$HECHO"; then ok "ya hecho: $*"; return; fi
  bash "$S/$1" "${@:2}"
  echo "$*" >> "$HECHO"
}
hacer 01-instalar.sh
hacer 02-servicios.sh
hacer 03-cliente-carga.sh
hacer 04-dimensionar.sh
hacer 05-autoescalado.sh inicial
hacer 06-verificar.sh
hacer 07-arranque-frio.sh inicial
hacer 08-prueba.sh rampa inicial
hacer 08-prueba.sh pico inicial
hacer 08-prueba.sh sostenida inicial
hacer 08-prueba.sh pico ajustada
hacer 07-arranque-frio.sh ajustada
paso "Resumen"
python_ load/analisis/resumen.py
ok "Terminado. Sube load/resultados al repositorio."
