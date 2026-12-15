#!/usr/bin/env bash
# Paso 5: carga sostenida + fallas.
#   t=0      empieza la carga (50 pedidos/s durante 300 s)
#   t=60 s   (a) se detiene el consumidor de facturación durante 70 s
#   t=160 s  (b) se detiene el nodo rabbitmq2 durante 60 s y luego se reincorpora
#   al final se espera a que se vacíen las colas y se ejecuta la verificación
#
# Uso: ./pruebas/prueba_fallas.sh          (opcional: TASA=50 DURACION=300 ./pruebas/prueba_fallas.sh)
set -uo pipefail
cd "$(dirname "$0")/.."

TASA=${TASA:-50}
DURACION=${DURACION:-300}
mkdir -p pruebas/resultados
LOG="pruebas/resultados/prueba-fallas-$(date +%Y%m%d-%H%M%S).log"
log() { echo "$(date +%H:%M:%S) | $*" | tee -a "$LOG"; }

log "Inicio de la carga: $TASA pedidos/s durante $DURACION s"
docker compose run --rm -T carga --tasa "$TASA" --duracion "$DURACION" >>"$LOG" 2>&1 &
PID_CARGA=$!

sleep 60
log "FALLA (a): se DETIENE el consumidor de facturación"
docker compose stop facturacion
sleep 70
log "Se REINICIA el consumidor de facturación"
docker compose start facturacion

sleep 30
log "FALLA (b): se DETIENE el nodo rabbitmq2 del clúster"
docker compose stop rabbitmq2
docker compose exec -T rabbitmq1 rabbitmqctl cluster_status 2>&1 | tee -a "$LOG" >/dev/null
sleep 60
log "Se REINCORPORA el nodo rabbitmq2"
docker compose start rabbitmq2

log "Esperando a que termine la carga..."
wait $PID_CARGA
grep "RESUMEN CARGA" "$LOG" | tail -1

log "Carga terminada. Esperando 3 minutos para que se vacíen colas, reintentos (hasta 2 min) y outbox..."
sleep 180

log "Verificación final"
./pruebas/verificar.sh 2>&1 | tee -a "$LOG"
log "Registro completo guardado en $LOG"
