#!/bin/bash
# Usuarios y bases. Las contraseñas llegan por variables de entorno (data/.env, fuera de Git).
set -e
psql -v ON_ERROR_STOP=1 -v app_pass="$APP_PASSWORD" -v lg_pass="$LOGIANDES_DB_PASSWORD" -v kc_pass="$KEYCLOAK_DB_PASSWORD" "$1" <<'SQL'
CREATE ROLE logiandes LOGIN PASSWORD :'lg_pass';        -- los cinco servicios de LogiAndes
CREATE ROLE keycloak  LOGIN PASSWORD :'kc_pass';        -- Keycloak, con su propia base
CREATE ROLE app       LOGIN PASSWORD :'app_pass';       -- generador de escrituras del experimento de failover
CREATE DATABASE logiandes OWNER logiandes;
CREATE DATABASE keycloak  OWNER keycloak;
\c logiandes
CREATE EXTENSION pg_stat_statements;
GRANT pg_read_all_stats TO logiandes;
CREATE TABLE prueba_failover (
  id     bigint PRIMARY KEY,
  creado timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE prueba_failover OWNER TO app;
SQL
