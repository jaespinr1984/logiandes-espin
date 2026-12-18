#!/bin/bash
# Stanza, comprobación del archivado y respaldo en MinIO. Hace un respaldo completo solo si no existe ninguno; si ya lo hay,
# un diferencial (los cambios desde el último completo).   Uso: ./06-respaldo-plataforma.sh
set -e
source "$(dirname "$0")/comun.sh"
pgbr() { docker exec -u postgres "$(primario)" bash -c "source /etc/pgbackrest-secretos.env && pgbackrest --stanza=logiandes $*"; }
intentar() {   # hasta 3 intentos: tras reiniciar el equipo, MinIO y el archivado tardan en ponerse al día
  for i in 1 2 3; do
    if pgbr "$@"; then return 0; fi
    echo "intento $i de 3 fallido: $*"; sleep 20; limpiar_abortados
  done
  echo "--- estado del archivado"
  docker exec -u postgres "$(primario)" psql -tAc "SELECT archived_count, failed_count, last_archived_wal, last_failed_wal, last_failed_time FROM pg_stat_archiver"
  docker exec "$(primario)" bash -c 'ls /var/spool/pgbackrest/archive/logiandes/out 2>/dev/null | tail -5; tail -5 /var/log/pgbackrest/logiandes-archive-push-async.log'
  return 1
}
limpiar_abortados() {
  # Un respaldo interrumpido deja backup.manifest.copy sin backup.manifest. pgBackRest quiere borrarlo antes de empezar otro, pero su
  # cuenta no puede borrar (protección contra ransomware, Tarea 4): lo retira la cuenta de administración. El bucket tiene
  # versiones, así que nada se destruye. Solo toca carpetas SIN manifiesto final: nunca un respaldo terminado.
  local base=logiandes/pg-backups/logiandes/backup/logiandes lista l
  lista=$(docker exec cliente-s3 mc ls --recursive "$base/" | awk '{print $NF}' | grep -E '^[0-9]{8}-[0-9]{6}F[^/]*/backup\.manifest' || true)
  for l in $(echo "$lista" | grep 'manifest\.copy$' | cut -d/ -f1 | sort -u); do
    if ! echo "$lista" | grep -qx "$l/backup.manifest"; then
      echo "Respaldo interrumpido $l: se retira"
      docker exec cliente-s3 mc rm --recursive --force "$base/$l/" | tail -1
    fi
  done
}
limpiar_abortados
intentar stanza-create
intentar check
TIPO=full
INFO=$(pgbr --output=json info)
case "$INFO" in *'"type":"full"'*) TIPO=diff;; esac
intentar --type=$TIPO backup
pgbr info | tee "$EVID/pgbackrest-info.txt"
