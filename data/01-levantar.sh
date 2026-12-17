#!/bin/bash
# Levanta etcd x3, PostgreSQL/Patroni x3 y HAProxy. Uso: ./01-levantar.sh   (lo llama "make up")
set -e
source "$(dirname "$0")/comun.sh"
if [ ! -f .env ]; then
  echo "Falta data/.env: lo genera scripts/plataforma/up.sh"
  exit 1
fi
docker compose up -d --build
echo "Esperando a que Patroni elija primario y se creen las replicas..."
for i in $(seq 1 60); do
  if [ "$(patroni_list 2>/dev/null | grep -cE 'streaming|Leader')" = "3" ]; then break; fi
  sleep 5
done
patroni_list | tee "$EVID/patronictl-list.txt"
[ "$(patroni_list | grep -cE 'streaming|Leader')" = "3" ] || { echo "El cluster no llego a 3 nodos"; exit 1; }
