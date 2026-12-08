#!/bin/bash
source "$(dirname "$0")/comun.sh"
docker exec cliente python /scripts/verificar-acceso.py | tee "$EVID/prueba-acceso.txt"
docker exec -u postgres "$(primario)" psql -c "SELECT rolname, left(rolpassword, 14) AS tipo_hash FROM pg_authid WHERE rolname IN ('app','replicador','postgres')" | tee -a "$EVID/prueba-acceso.txt"
docker exec -u postgres "$(primario)" psql -c "SELECT type, database, user_name, address, netmask, auth_method FROM pg_hba_file_rules" | tee -a "$EVID/prueba-acceso.txt"
