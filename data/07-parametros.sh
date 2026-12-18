#!/bin/bash
# Parámetros de PostgreSQL ajustados tras medir la plataforma completa (proyecto final). Se puede repetir.
#  archive_timeout 60 s -> 5 min: cada minuto se cerraba y archivaba un segmento de 16 MB casi vacío, en 3 nodos y MinIO,
#    sobre un único disco. Con 5 min la pérdida máxima ante la caída TOTAL del sitio es de 5 min (objetivo RPO <= 15 min).
#    Ante la caída de un nodo el RPO sigue siendo 0: lo da la réplica síncrona, no el archivado.
#  wal_compression y puntos de control más espaciados: menos escritura en disco.
set -e
source "$(dirname "$0")/comun.sh"
P=$(primario)
docker exec "$P" patronictl -c /etc/patroni/patroni.yml edit-config --force -p archive_timeout=300 -p wal_compression=on -p checkpoint_timeout=15min -p max_wal_size=2GB -p commit_delay=1000 -p commit_siblings=5
sleep 12
sql "SELECT name || ' = ' || current_setting(name) FROM unnest(ARRAY['archive_timeout','wal_compression','checkpoint_timeout','max_wal_size','commit_delay','synchronous_standby_names']) name"
