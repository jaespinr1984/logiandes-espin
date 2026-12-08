FROM postgres:17

RUN apt-get update \
 && apt-get install -y --no-install-recommends patroni python3-etcd pgbackrest cron curl ca-certificates \
 && rm -rf /var/lib/apt/lists/* \
 && mkdir -p /var/log/pgbackrest /var/lib/pgbackrest /var/spool/pgbackrest \
 && chown -R postgres:postgres /var/log/pgbackrest /var/lib/pgbackrest /var/spool/pgbackrest

COPY entrypoint.sh /usr/local/bin/logiandes-entrypoint.sh
COPY respaldo-diferencial.sh /usr/local/bin/respaldo-diferencial.sh
RUN chmod +x /usr/local/bin/logiandes-entrypoint.sh /usr/local/bin/respaldo-diferencial.sh

ENTRYPOINT ["/usr/local/bin/logiandes-entrypoint.sh"]
