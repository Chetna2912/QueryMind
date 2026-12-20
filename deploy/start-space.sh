#!/bin/bash
set -Eeuo pipefail

if [[ "$#" -gt 1 || ( "$#" -eq 1 && "$1" != "postgres" ) ]]; then
    echo "This image runs the PostgreSQL-backed QueryMind service; only the default 'postgres' command is supported" >&2
    exit 64
fi

export POSTGRES_USER="${POSTGRES_USER:-querymind}"
export POSTGRES_DB="${POSTGRES_DB:-querymind}"
export POSTGRES_PASSWORD="${POSTGRES_PASSWORD:-querymind_dev}"
export READONLY_DATABASE_PASSWORD="${READONLY_DATABASE_PASSWORD:-readonly_dev}"
export PGPORT=5432

build_database_url() {
    QUERYMIND_URL_ROLE="$1" /opt/venv/bin/python - <<'PY'
import os
from urllib.parse import quote

database = quote(os.environ["POSTGRES_DB"], safe="")
if os.environ["QUERYMIND_URL_ROLE"] == "readonly":
    user = "querymind_readonly"
    password = os.environ["READONLY_DATABASE_PASSWORD"]
else:
    user = os.environ["POSTGRES_USER"]
    password = os.environ["POSTGRES_PASSWORD"]
print(f"postgresql://{quote(user, safe='')}:{quote(password, safe='')}@127.0.0.1:5432/{database}")
PY
}

export DATABASE_URL="${DATABASE_URL:-$(build_database_url write)}"
export READONLY_DATABASE_URL="${READONLY_DATABASE_URL:-$(build_database_url readonly)}"

/usr/local/bin/docker-entrypoint.sh postgres -p 5432 -c listen_addresses=127.0.0.1 &
postgres_pid=$!
api_pid=

cleanup() {
    trap - EXIT INT TERM
    if [ -n "$api_pid" ]; then
        kill "$api_pid" 2>/dev/null || true
    fi
    kill "$postgres_pid" 2>/dev/null || true
    if [ -n "$api_pid" ]; then
        wait "$api_pid" 2>/dev/null || true
    fi
    wait "$postgres_pid" 2>/dev/null || true
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

postgres_ready=false
for ((attempt = 1; attempt <= 120; attempt++)); do
    if pg_isready -h 127.0.0.1 -p 5432 -U "$POSTGRES_USER" -d "$POSTGRES_DB" >/dev/null 2>&1; then
        postgres_ready=true
        break
    fi
    if ! kill -0 "$postgres_pid" 2>/dev/null; then
        echo "PostgreSQL exited before becoming ready" >&2
        exit 1
    fi
    sleep 1
done

if [[ "$postgres_ready" != true ]]; then
    echo "PostgreSQL did not become ready within 120 seconds" >&2
    exit 1
fi

PGHOST=/var/run/postgresql \
    PGUSER="$POSTGRES_USER" \
    PGDATABASE="$POSTGRES_DB" \
    PGPASSWORD="$POSTGRES_PASSWORD" \
    psql \
        --username "$POSTGRES_USER" \
        --dbname "$POSTGRES_DB" \
        --set ON_ERROR_STOP=1 \
        --set readonly_password="$READONLY_DATABASE_PASSWORD" \
        --file /app/db/init_readonly.sql

PGHOST=/var/run/postgresql \
    PGUSER="$POSTGRES_USER" \
    PGDATABASE="$POSTGRES_DB" \
    PGPASSWORD="$POSTGRES_PASSWORD" \
    /opt/venv/bin/python /app/db/seed_data.py

cd /app/backend
/opt/venv/bin/uvicorn app.main:app --host 0.0.0.0 --port "${PORT:-10000}" &
api_pid=$!

if wait -n -p exited_pid "$postgres_pid" "$api_pid"; then
    exit_status=0
else
    exit_status=$?
fi

if [[ "$exited_pid" == "$postgres_pid" ]]; then
    echo "PostgreSQL exited unexpectedly (status ${exit_status})" >&2
else
    echo "FastAPI exited unexpectedly (status ${exit_status})" >&2
fi
if [[ "$exit_status" -eq 0 ]]; then
    exit_status=1
fi
exit "$exit_status"
