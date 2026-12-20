#!/bin/bash
set -Eeuo pipefail

echo "[schema] Initializing database schema and read-only role..."

# The official PostgreSQL entrypoint uses a Unix socket for first-run initialization.
export PGHOST=/var/run/postgresql
export PGPORT=5433
export PGUSER="${POSTGRES_USER}"
export PGDATABASE="${POSTGRES_DB}"
export PGPASSWORD="${POSTGRES_PASSWORD}"

psql \
    --no-psqlrc \
    --username "$POSTGRES_USER" \
    --dbname "$POSTGRES_DB" \
    --set ON_ERROR_STOP=1 \
    --set readonly_password="$READONLY_DATABASE_PASSWORD" \
    --file /app/db/init_readonly.sql

echo "[schema] SQL initialization finished."
