#!/bin/bash
set -e
source "$(dirname "$0")/comun.sh"
SALIDA="$EVID/04-cifrado-rotacion.txt"
OBJ1=logiandes/documentos/2026/10/guia-0001.pdf
OBJ2=logiandes/documentos/2026/10/guia-0002.pdf
OBJ3=logiandes/documentos/2026/10/guia-0003.pdf

crear_clave() {
  if mcx admin kms key list logiandes 2>/dev/null | grep -qw "$1"; then
    echo "La clave $1 ya existe"
  else
    mcx admin kms key create logiandes "$1"
  fi
}

clave_de() {
  mcx stat --json "$1" | tr ',' '\n' | grep -o 'arn:aws:kms:[a-z0-9-]*' | head -1
}

contenido() {
  for i in $(seq 1 40); do echo "LOGIANDES-$1-DATO-PERSONAL-RUC-1790012345001"; done
}

buscar_en_disco() {
  local ruta=$1 texto=$2 total=0 n
  for m in minio1 minio2 minio3 minio4; do
    n=$(docker exec "$m" sh -c "cat /data/$ruta/xl.meta /data/$ruta/*/part.* 2>/dev/null" | grep -a -c "$texto" || true)
    total=$((total + n))
  done
  echo "$total"
}

{
  titulo "1. Claves KMS por dominio (se guardan en Vault a traves de KES)"
  crear_clave clave-documentos
  crear_clave clave-evidencias
  crear_clave clave-respaldos
  mcx admin kms key list logiandes

  titulo "2. Cifrado por defecto SSE-KMS en cada bucket"
  mcx encrypt set sse-kms clave-documentos logiandes/documentos
  mcx encrypt set sse-kms clave-evidencias logiandes/evidencias
  mcx encrypt set sse-kms clave-respaldos logiandes/pg-backups
  for b in documentos evidencias pg-backups; do
    mcx encrypt info "logiandes/$b"
  done

  titulo "3. Objeto subido con la clave original"
  contenido GUIA-0001 | docker exec -i cliente-s3 mc pipe "$OBJ1"
  mcx stat "$OBJ1" | grep -iE "Name|Size|Encrypt|SSE|kms"
  echo "Clave usada por guia-0001: $(clave_de "$OBJ1")"

  titulo "4. El dato en disco esta cifrado (busqueda del texto en las 4 unidades)"
  echo "Objeto SIN cifrar (bucket tolerancia, base.txt), texto 'objeto': $(buscar_en_disco tolerancia/base.txt 'objeto') coincidencias"
  echo "Objeto CIFRADO (documentos, guia-0001.pdf), texto 'LOGIANDES': $(buscar_en_disco documentos/2026/10/guia-0001.pdf 'LOGIANDES') coincidencias"

  titulo "5. Rotacion: nueva clave clave-documentos-2 como clave por defecto"
  crear_clave clave-documentos-2
  mcx encrypt set sse-kms clave-documentos-2 logiandes/documentos
  mcx encrypt info logiandes/documentos
  contenido GUIA-0002 | docker exec -i cliente-s3 mc pipe "$OBJ2"
  echo "Clave usada por guia-0001 (objeto antiguo): $(clave_de "$OBJ1")"
  echo "Clave usada por guia-0002 (objeto nuevo):   $(clave_de "$OBJ2")"
  echo -n "Lectura de guia-0001 con la clave original: "
  mcx cat "$OBJ1" | head -1
  echo -n "Lectura de guia-0002 con la clave nueva:    "
  mcx cat "$OBJ2" | head -1

  titulo "6. Re-cifrado de los objetos antiguos con la clave nueva (copia sobre si mismos)"
  while read -r ruta; do
    [ -z "$ruta" ] && continue
    k=$(clave_de "logiandes/documentos/$ruta")
    if [ "$k" != "arn:aws:kms:clave-documentos-2" ]; then
      mcx cp --quiet --enc-kms "logiandes/documentos/=clave-documentos-2" "logiandes/documentos/$ruta" "logiandes/documentos/$ruta" > /dev/null
      echo "  re-cifrado: $ruta (antes: ${k:-sin clave})"
    fi
  done < <(mcx ls --recursive logiandes/documentos | awk '{print $NF}' | tr -d '\r')
  echo "Versiones de guia-0001 (la version anterior v1 sigue cifrada con la clave original):"
  mcx ls --versions "$OBJ1"

  titulo "7. Verificacion antes de retirar la clave anterior"
  PENDIENTES=0
  while read -r ruta; do
    [ -z "$ruta" ] && continue
    k=$(clave_de "logiandes/documentos/$ruta")
    echo "  $ruta -> $k"
    if [ "$k" != "arn:aws:kms:clave-documentos-2" ]; then PENDIENTES=$((PENDIENTES + 1)); fi
  done < <(mcx ls --recursive logiandes/documentos | awk '{print $NF}' | tr -d '\r')
  echo "Objetos actuales que aun usan otra clave: $PENDIENTES"

  if [ "$PENDIENTES" = "0" ]; then
    titulo "8. Retiro de la clave anterior"
    echo "Se eliminan las versiones no actuales (son copias identicas cifradas con la clave vieja)"
    mcx rm --recursive --versions --non-current --force logiandes/documentos/
    kes_admin key rm clave-documentos
    echo "Claves en KES despues del retiro:"
    kes_admin key ls
    echo -n "Lectura de guia-0001 tras retirar la clave: "
    mcx cat "$OBJ1" | head -1
    echo -n "Lectura de guia-0002 tras retirar la clave: "
    mcx cat "$OBJ2" | head -1
    contenido GUIA-0003 | docker exec -i cliente-s3 mc pipe "$OBJ3"
    echo "Clave usada por guia-0003 (subido despues del retiro): $(clave_de "$OBJ3")"
  else
    echo "Hay objetos pendientes: NO se retira la clave anterior"
  fi

  titulo "9. Jerarquia: claves guardadas en Vault (solo nombres)"
  vault_root list kv/logiandes
  echo "Metadatos de cifrado de guia-0002 (la DEK viaja sellada dentro del objeto):"
  mcx stat --json "$OBJ2" | tr ',' '\n' | grep -iE "Sealed-Key|Kms-Key-Id|Server-Side-Encryption" || true
} 2>&1 | tee "$SALIDA"
