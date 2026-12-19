#!/bin/bash
set -e

export PGHOST="${PGHOST:-/var/run/postgresql}"
export PGUSER="${PGUSER:-$POSTGRES_USER}"
export PGDATABASE="${PGDATABASE:-$POSTGRES_DB}"
export PGPASSWORD="${PGPASSWORD:-$POSTGRES_PASSWORD}"

/opt/venv/bin/python /app/db/seed_data.py
