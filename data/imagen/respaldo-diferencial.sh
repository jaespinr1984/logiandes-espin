#!/bin/bash
source /etc/pgbackrest-secretos.env
if curl -sf http://localhost:8008/primary > /dev/null; then
  pgbackrest --stanza=logiandes --type=diff backup
fi
