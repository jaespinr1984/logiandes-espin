#!/bin/bash
# Deja MinIO listo para la plataforma: claves KMS, buckets cifrados y versionados, y cuentas de mínimo privilegio.
# (Las pruebas detalladas de la Tarea 4 siguen en 02, 03 y 04.)  Uso: ./07-aprovisionar.sh
set -e
source "$(dirname "$0")/comun.sh"
for k in clave-documentos clave-evidencias clave-respaldos; do
  mcx admin kms key list logiandes 2>/dev/null | grep -qw "$k" || mcx admin kms key create logiandes "$k"
done
preparar() {  # preparar <bucket> <clave>
  mcx mb --ignore-existing "logiandes/$1"
  mcx version enable "logiandes/$1"
  mcx encrypt set sse-kms "$2" "logiandes/$1"
}
preparar pg-backups clave-respaldos
preparar documentos clave-documentos
preparar evidencias clave-evidencias
cuenta() {  # cuenta <usuario> <politica> <secreto>
  mcx admin policy create logiandes "$2" "/politicas/$2.json" > /dev/null
  mcx admin user add logiandes "$1" "$3" > /dev/null
  mcx admin policy attach logiandes "$2" --user "$1" > /dev/null 2>&1 || true
  echo "Cuenta $1 -> politica $2"
}
cuenta pgbackrest pgbackrest "$PGBACKREST_S3_SECRET"
cuenta pgbackrest-expira pgbackrest-expira "$PGBACKREST_EXPIRA_S3_SECRET"
cuenta svc-documentos svc-documentos "$DOCUMENTOS_S3_SECRET"
cuenta svc-evidencias svc-evidencias "$EVIDENCIAS_S3_SECRET"
cuenta auditoria auditoria-lectura "$AUDITORIA_S3_SECRET"
