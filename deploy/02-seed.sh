#!/bin/bash
set -Eeuo pipefail

# Always seed the embedded PostgreSQL database, not an external host.
export PGHOST=/var/run/postgresql
export PGPORT=5433
export PGUSER="${POSTGRES_USER}"
export PGDATABASE="${POSTGRES_DB}"
export PGPASSWORD="${POSTGRES_PASSWORD}"

echo "[seed] Checking sample dataset..."
/opt/venv/bin/python -u /app/db/seed_data.py
echo "[seed] Dataset ready."
