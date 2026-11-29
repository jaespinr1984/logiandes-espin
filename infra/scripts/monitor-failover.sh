#!/usr/bin/env bash
# Monitor de disponibilidad durante la prueba de falla.
# Uso: LB=<ip_del_balanceador> ./scripts/monitor-failover.sh
# Registra cada segundo: hora, código HTTP, tiempo total y nodo que atiende.
set -u
: "${LB:?Define LB con la IP del balanceador: export LB=\$(tofu output -raw lb_ip)}"
LOG="evidencias/failover-$(date +%Y%m%d-%H%M%S).log"
mkdir -p evidencias
echo "Registrando en $LOG (Ctrl+C para terminar; mantener al menos 3 minutos)"
while true; do
  printf '%s ' "$(date +%T)"
  curl -s -m 2 -o /dev/null -w '%{http_code} %{time_total}s ' "http://$LB/healthz"
  curl -s -m 2 "http://$LB/" | grep -o 'nodo-[a-z0-9-]*' || echo 'sin-respuesta'
  sleep 1
done | tee "$LOG"
