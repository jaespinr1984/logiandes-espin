#!/usr/bin/env bash
# Experimento 2: muere el primario de PostgreSQL (kill -9).
# Hipótesis: Patroni promueve una réplica síncrona en menos de 60 s, RPO 0 (ninguna escritura confirmada se pierde) y nunca hay
# dos primarios. Se mide dos veces: pedidos reales por la API, y escrituras secuenciales directas (método de la Tarea 3).
set -euo pipefail
. "$(dirname "$0")/comun.sh"
sql_bd -c "TRUNCATE prueba_failover" < /dev/null
empezar 2-base 5m
LIDER=$(primario_bd); R=/evidencias/final/caos/2-base
trap 'docker start "$LIDER" >/dev/null 2>&1 || true' EXIT
docker exec "$LIDER" patronictl -c /etc/patroni/patroni.yml list | tee "$D/patroni-antes.txt"
docker exec -d cliente python /scripts/carga.py --segundos 150 --tasa 20 --salida $R/escrituras.csv --ack $R/ack.txt
sleep 20
docker exec cliente date +%s.%N > "$D/caida.txt"
marca fallo "kill -9 a $LIDER"
docker kill --signal KILL "$LIDER"
sleep 45
N=$(primario_bd); echo "nuevo primario: $N"
docker exec "$N" patronictl -c /etc/patroni/patroni.yml list | tee "$D/patroni-durante.txt"
sleep 95
docker start "$LIDER" >/dev/null
marca restaurado "$LIDER vuelve como réplica"
sleep 40
docker exec "$N" patronictl -c /etc/patroni/patroni.yml list | tee "$D/patroni-despues.txt"
docker exec cliente python /scripts/medir.py --modo pf-final --csv $R/escrituras.csv --ack $R/ack.txt --caida $R/caida.txt | tee "$D/escrituras-resultado.txt"
terminar
