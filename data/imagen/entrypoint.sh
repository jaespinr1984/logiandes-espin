#!/bin/bash
set -e

DATA=/var/lib/postgresql/data
mkdir -p "$DATA"
chown postgres:postgres "$DATA"
chmod 700 "$DATA"

env | grep -E '^PGBACKREST_' | sed 's/^/export /' > /etc/pgbackrest-secretos.env
chown postgres:postgres /etc/pgbackrest-secretos.env
chmod 600 /etc/pgbackrest-secretos.env

mkdir -p /etc/cron.d
echo "0 2 * * * postgres /usr/local/bin/respaldo-diferencial.sh >> /var/log/pgbackrest/cron.log 2>&1" > /etc/cron.d/pgbackrest
chmod 644 /etc/cron.d/pgbackrest
cron

exec gosu postgres patroni /etc/patroni/patroni.yml
