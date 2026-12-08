#!/bin/bash
set -e
source "$(dirname "$0")/comun.sh"
SALIDA="$EVID/03-buckets-politicas.txt"

crear_cuenta() {
  local usuario=$1 politica=$2 secreto=$3
  mcx admin policy create logiandes "$politica" "/politicas/$politica.json" > /dev/null
  mcx admin user add logiandes "$usuario" "$secreto" > /dev/null
  mcx admin policy attach logiandes "$politica" --user "$usuario" > /dev/null 2>&1 || true
  mcx alias set "$usuario" "$S3" "$usuario" "$secreto" > /dev/null
  echo "Cuenta $usuario -> politica $politica"
}

esperado() {
  local cuenta=$1 op=$2 bucket=$3
  case "$cuenta" in
    pgbackrest) [ "$bucket" = "pg-backups" ] && [ "$op" != "borrar" ] && echo PERMITIDO && return ;;
    pgbackrest-expira) [ "$bucket" = "pg-backups" ] && echo PERMITIDO && return ;;
    svc-documentos) [ "$bucket" = "documentos" ] && [ "$op" != "borrar" ] && echo PERMITIDO && return ;;
    svc-evidencias) [ "$bucket" = "evidencias" ] && [ "$op" != "borrar" ] && echo PERMITIDO && return ;;
    auditoria) { [ "$op" = "leer" ] || [ "$op" = "listar" ]; } && echo PERMITIDO && return ;;
  esac
  echo DENEGADO
}

probar() {
  local cuenta=$1 op=$2 bucket=$3 r=DENEGADO
  case "$op" in
    escribir) echo "prueba de $cuenta" | docker exec -i cliente-s3 mc pipe "$cuenta/$bucket/pruebas/$cuenta.txt" > /dev/null 2>&1 && r=PERMITIDO ;;
    leer) mcx cat "$cuenta/$bucket/pruebas/semilla.txt" > /dev/null 2>&1 && r=PERMITIDO ;;
    listar) mcx ls "$cuenta/$bucket/pruebas/" > /dev/null 2>&1 && r=PERMITIDO ;;
    borrar)
      echo "objeto a borrar" | docker exec -i cliente-s3 mc pipe "logiandes/$bucket/pruebas/borrar-$cuenta.txt" > /dev/null
      mcx rm "$cuenta/$bucket/pruebas/borrar-$cuenta.txt" > /dev/null 2>&1 && r=PERMITIDO ;;
  esac
  local e
  e=$(esperado "$cuenta" "$op" "$bucket")
  local ok=OK
  [ "$r" = "$e" ] || ok="NO COINCIDE"
  printf "%-18s %-9s %-11s %-10s %-10s %s\n" "$cuenta" "$op" "$bucket" "$r" "$e" "$ok"
}

{
  titulo "Buckets y versionado"
  for b in pg-backups documentos evidencias; do
    mcx mb --ignore-existing "logiandes/$b"
  done
  mcx version enable logiandes/documentos
  mcx version enable logiandes/pg-backups
  for b in pg-backups documentos evidencias; do
    echo -n "$b: "
    mcx version info "logiandes/$b"
  done

  titulo "Cuotas (volumen estimado en el informe)"
  mcx quota set logiandes/documentos --size 2TiB
  mcx quota set logiandes/evidencias --size 1TiB
  mcx quota set logiandes/pg-backups --size 200GiB
  for b in pg-backups documentos evidencias; do
    mcx quota info "logiandes/$b"
  done

  titulo "Ciclo de vida: versiones antiguas de pg-backups se eliminan a los 30 dias"
  if ! mcx ilm rule ls logiandes/pg-backups 2>/dev/null | grep -q "30"; then
    mcx ilm rule add --noncurrent-expire-days 30 --expire-delete-marker logiandes/pg-backups
  fi
  mcx ilm rule ls logiandes/pg-backups

  titulo "Politicas y cuentas por servicio"
  crear_cuenta pgbackrest pgbackrest "$PGBACKREST_S3_SECRET"
  crear_cuenta pgbackrest-expira pgbackrest-expira "$PGBACKREST_EXPIRA_S3_SECRET"
  crear_cuenta svc-documentos svc-documentos "$DOCUMENTOS_S3_SECRET"
  crear_cuenta svc-evidencias svc-evidencias "$EVIDENCIAS_S3_SECRET"
  crear_cuenta auditoria auditoria-lectura "$AUDITORIA_S3_SECRET"
  mcx admin user ls logiandes

  titulo "Matriz de pruebas de acceso (permitido y denegado)"
  for b in pg-backups documentos evidencias; do
    echo "semilla de $b" | docker exec -i cliente-s3 mc pipe "logiandes/$b/pruebas/semilla.txt" > /dev/null
  done
  printf "%-18s %-9s %-11s %-10s %-10s %s\n" CUENTA OPERACION BUCKET RESULTADO ESPERADO VERIFICACION
  for c in pgbackrest pgbackrest-expira svc-documentos svc-evidencias auditoria; do
    for b in pg-backups documentos evidencias; do
      for op in escribir leer listar borrar; do
        probar "$c" "$op" "$b"
      done
    done
  done

  titulo "Detalle del error cuando pgbackrest intenta borrar"
  mcx rm pgbackrest/pg-backups/pruebas/semilla.txt 2>&1 || true
  titulo "Detalle del error cuando svc-documentos intenta leer evidencias"
  mcx cat svc-documentos/evidencias/pruebas/semilla.txt 2>&1 || true
} 2>&1 | tee "$SALIDA"
