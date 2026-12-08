#!/bin/bash
set -e
psql -v ON_ERROR_STOP=1 -v app_pass="$APP_PASSWORD" "$1" <<'SQL'
CREATE ROLE app LOGIN PASSWORD :'app_pass';
CREATE DATABASE logiandes OWNER app;
\c logiandes
SET ROLE app;
CREATE TABLE prueba_failover (
  id     bigint PRIMARY KEY,
  creado timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE pedidos (
  id      bigserial PRIMARY KEY,
  cliente text NOT NULL,
  estado  text NOT NULL DEFAULT 'CREADO',
  creado  timestamptz NOT NULL DEFAULT now()
);
INSERT INTO pedidos (cliente)
SELECT 'cliente-' || (g % 150) FROM generate_series(1, 1000) g;
SQL
