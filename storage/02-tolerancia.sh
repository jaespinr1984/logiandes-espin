#!/bin/bash
set -e
source "$(dirname "$0")/comun.sh"
SALIDA="$EVID/02-tolerancia.txt"

prueba() {
  local etiqueta=$1
  if echo "objeto escrito con $etiqueta $(date -u +%H:%M:%S)" | docker exec -i cliente-s3 mc pipe "logiandes/tolerancia/$etiqueta.txt" > /dev/null 2>&1; then
    echo "ESCRITURA ($etiqueta): OK"
  else
    echo "ESCRITURA ($etiqueta): FALLA"
  fi
  if mcx cat logiandes/tolerancia/base.txt > /dev/null 2>&1; then
    echo "LECTURA de base.txt ($etiqueta): OK"
  else
    echo "LECTURA de base.txt ($etiqueta): FALLA"
  fi
}

{
  titulo "TLS en todas las comunicaciones"
  docker run --rm -i --network logiandes-red-datos -v logiandes-almacen_certs-publicos:/c:ro postgres:17 bash -s < scripts/verificar-tls.sh

  titulo "Paridad configurada"
  docker exec minio1 env | grep MINIO_STORAGE_CLASS_STANDARD
  mcx admin info logiandes | tail -2

  titulo "Estado inicial (4 de 4 unidades)"
  mcx mb --ignore-existing logiandes/tolerancia
  echo "objeto base escrito con 4 unidades" | docker exec -i cliente-s3 mc pipe logiandes/tolerancia/base.txt
  prueba 4-unidades

  titulo "Se detiene minio4 (queda 3 de 4)"
  docker stop minio4 > /dev/null
  sleep 15
  mcx admin info logiandes | tail -1
  prueba 3-unidades

  titulo "Se detiene tambien minio3 (queda 2 de 4)"
  docker stop minio3 > /dev/null
  sleep 15
  mcx admin info logiandes 2>&1 | tail -1 || true
  prueba 2-unidades

  titulo "Se reinician minio3 y minio4"
  docker start minio3 minio4 > /dev/null
  for i in $(seq 1 30); do
    if mcx admin info logiandes 2>/dev/null | grep -q "4 drives online"; then break; fi
    sleep 3
  done
  mcx admin info logiandes | tail -1
  prueba recuperado
  mcx ls logiandes/tolerancia
} 2>&1 | tee "$SALIDA"
