#!/bin/bash
set -e
source "$(dirname "$0")/comun.sh"
MODO=$1
if [ "$MODO" = "sincrono" ]; then
  AJUSTE="-s synchronous_mode=quorum -s synchronous_node_count=1"
elif [ "$MODO" = "asincrono" ]; then
  AJUSTE="-s synchronous_mode=false"
else
  echo "Uso: ./04-failover.sh asincrono   o   ./04-failover.sh sincrono"
  exit 1
fi

LIDER=$(primario)
docker exec "$LIDER" patronictl -c /etc/patroni/patroni.yml edit-config --force $AJUSTE
sleep 20
patroni_list | tee "$EVID/patroni-antes-$MODO.txt"
sql "SHOW synchronous_standby_names" | tee -a "$EVID/patroni-antes-$MODO.txt"
sql "TRUNCATE prueba_failover"

echo "Iniciando carga de 120 s (50 escrituras/s)..."
docker exec -d cliente python /scripts/carga.py --segundos 120 --salida /evidencias/carga-$MODO.csv --ack /evidencias/ultimo-ack-$MODO.txt
sleep 30

echo "Provocando la caida abrupta del primario $LIDER (kill -9)..."
docker exec cliente date +%s.%N > "$EVID/caida-$MODO.txt"
docker kill --signal KILL "$LIDER"
date -u +"%Y-%m-%d %H:%M:%S UTC  caida de $LIDER" | tee "$EVID/bitacora-$MODO.txt"

echo "Esperando a que termine la carga..."
sleep 95
docker exec cliente python /scripts/medir.py --modo "$MODO" --csv /evidencias/carga-$MODO.csv --ack /evidencias/ultimo-ack-$MODO.txt --caida /evidencias/caida-$MODO.txt
patroni_list | tee "$EVID/patroni-despues-$MODO.txt"

echo "Reincorporando el antiguo primario $LIDER..."
docker start "$LIDER"
sleep 45
patroni_list | tee "$EVID/reincorporacion-$MODO.txt"
docker logs "$LIDER" 2>&1 | grep -iE "rewind|demot|following|starting as a secondary|replica" | tail -15 | tee -a "$EVID/reincorporacion-$MODO.txt"
