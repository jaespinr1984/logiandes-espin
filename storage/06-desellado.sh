#!/bin/bash
set -e
source "$(dirname "$0")/comun.sh"
SALIDA="$EVID/06-desellado.txt"
{
  titulo "1. Reinicio de Vault (simula un reinicio del servidor)"
  docker restart vault > /dev/null
  sleep 5
  docker exec vault vault status 2>&1 | grep -E "Initialized|Sealed|Unseal Progress" || true

  titulo "2. Con Vault sellado, KES no puede crear ni leer claves en Vault"
  kes_admin key create clave-prueba-sellado 2>&1 || true

  titulo "3. Procedimiento de desellado (3 de 5 partes Shamir)"
  ./desellar-vault.sh

  titulo "4. Servicio restablecido"
  for i in $(seq 1 30); do
    if kes_admin key ls > /dev/null 2>&1; then break; fi
    sleep 2
  done
  echo "KES reconectado a Vault despues de $((i * 2)) s aprox."
  kes_admin key ls
  mcx admin kms key status logiandes clave-documentos-2
  echo -n "Lectura de guia-0002: "
  mcx cat logiandes/documentos/2026/10/guia-0002.pdf | head -1
} 2>&1 | tee "$SALIDA"
