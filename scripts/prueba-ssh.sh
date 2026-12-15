#!/usr/bin/env bash
# Evidencia del endurecimiento SSH. Uso: BASTION=<ip> NODO=<ip_privada> ./scripts/prueba-ssh.sh
set -u
: "${BASTION:?export BASTION=\$(tofu output -raw bastion_ip)}"
KEY="$HOME/.ssh/logiandes"
echo "== 1) Intento con contraseña (debe fallar: Permission denied (publickey))"
ssh -o PreferredAuthentications=password -o PubkeyAuthentication=no -o ConnectTimeout=5 deploy@"$BASTION" true
echo "== 2) Intento como root con la llave (debe fallar)"
ssh -i "$KEY" -o ConnectTimeout=5 root@"$BASTION" true
echo "== 3) Acceso correcto con llave como deploy (debe funcionar)"
ssh -i "$KEY" -o ConnectTimeout=5 deploy@"$BASTION" 'hostname; sudo sshd -T | grep -Ei "passwordauthentication|permitrootlogin|allowusers"'
if [ -n "${NODO:-}" ]; then
  echo "== 4) Nodo de app directo desde Internet (debe fallar por timeout: no tiene IP pública)"
  ssh -i "$KEY" -o ConnectTimeout=5 deploy@"$NODO" true
  echo "== 5) Nodo de app vía bastión con ProxyJump (debe funcionar)"
  ssh -i "$KEY" -o ProxyCommand="ssh -i '$KEY' -W %h:%p deploy@$BASTION" -o ConnectTimeout=5 deploy@"$NODO" 'hostname; systemctl is-active logiandes-app'
fi
