#!/usr/bin/env bash
# Qué proceso gasta el procesador, en reposo y con 5 solicitudes/s constantes. Unos 6 minutos. No cambia nada.
set -uo pipefail
export BASE=5
. "$(dirname "$0")/comun.sh"
exec > >(tee "$SECRETOS/perfil.txt") 2>&1
linux_() { docker run --rm --privileged --pid host --entrypoint python -v "$(ruta_docker "$RAIZ/scripts/plataforma"):/p:ro" logiandes/servicios:pf5 /p/procesos.py 20 < /dev/null; }
windows_() { powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$RAIZ/scripts/plataforma/procesos.ps1" < /dev/null | tr -d '\r'; }
trap 'docker rm -f k6-perfil >/dev/null 2>&1; limite_borde normal' EXIT
limite_borde prueba; sleep 45
paso "EN REPOSO"; linux_; windows_
. "$SECRETOS/carga.env"
docker run -d --name k6-perfil -u 0 $RED_K6 -v "$(ruta_docker "$RAIZ/load"):/load:ro" -v "$(ruta_docker "$SECRETOS")/ca.crt:/ca.crt:ro" \
  -e SSL_CERT_FILE=/ca.crt -e PERFIL=moderada -e BASE=5 -e SECRETO="$SECRETO_CARGA" "$K6_IMAGEN" run --quiet /load/escenarios.js >/dev/null
sleep 100
paso "CON 5 SOLICITUDES/S"; linux_; windows_; linux_
kubectl top pods -A --sum --sort-by=cpu | head -20
docker stop -t 20 k6-perfil >/dev/null; docker logs k6-perfil 2>&1 | grep -E 'http_req_duration|http_req_failed|http_reqs'
echo "FIN-PERFIL"
