#!/bin/bash
set -e

echo "Creating Security OS databases and users..."

psql -v ON_ERROR_STOP=1 \
  --username "$POSTGRES_USER" \
  --dbname "$POSTGRES_DB" <<EOSQL

CREATE USER n8n_user
WITH PASSWORD '${N8N_DB_PASSWORD}';

CREATE DATABASE n8n
OWNER n8n_user;

REVOKE ALL ON DATABASE n8n FROM PUBLIC;


CREATE USER security_app
WITH PASSWORD '${SECURITY_DB_PASSWORD}';

CREATE DATABASE security_os
OWNER security_app;

REVOKE ALL ON DATABASE security_os FROM PUBLIC;

EOSQL

psql -v ON_ERROR_STOP=1 \
  --username "$POSTGRES_USER" \
  --dbname security_os <<EOSQL

CREATE EXTENSION IF NOT EXISTS pgcrypto;

EOSQL

echo "Database initialization complete."
