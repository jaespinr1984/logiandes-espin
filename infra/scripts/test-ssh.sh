#!/usr/bin/env bash
set -euo pipefail
BASTION="${1:?IP pública del bastión}"
APP="${2:?IP privada del nodo app}"
KEY="${3:?Ruta a clave privada}"
set +e
ssh -o BatchMode=yes -o PreferredAuthentications=password -o PubkeyAuthentication=no deploy@"$BASTION" true
printf 'password_exit=%s (se espera diferente de 0)\n' "$?"
ssh -i "$KEY" -o BatchMode=yes root@"$BASTION" true
printf 'root_exit=%s (se espera diferente de 0)\n' "$?"
ssh -i "$KEY" -J deploy@"$BASTION" deploy@"$APP" 'hostname; systemctl is-active logiandes'
printf 'proxyjump_exit=%s (se espera 0)\n' "$?"
