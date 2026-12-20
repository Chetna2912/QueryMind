#!/bin/bash
set -Eeuo pipefail

if [[ "$#" -gt 1 || ( "$#" -eq 1 && "$1" != "postgres" ) ]]; then
    echo "This image supports only the default 'postgres' command." >&2
    exit 64
fi

export POSTGRES_USER="${POSTGRES_USER:-querymind}"
export POSTGRES_DB="${POSTGRES_DB:-querymind}"
# Development defaults only. Set strong secrets in Render's environment.
export POSTGRES_PASSWORD="${POSTGRES_PASSWORD:-querymind_dev}"
export READONLY_DATABASE_PASSWORD="${READONLY_DATABASE_PASSWORD:-readonly_dev}"
export PGPORT=5432
export PORT="${PORT:-10000}"
export PYTHONUNBUFFERED=1

log() {
    printf '[startup] %s\n' "$*"
}

if ! [[ "$PORT" =~ ^[1-9][0-9]{0,4}$ ]] || (( PORT > 65535 )); then
    echo "[startup] Invalid HTTP PORT: $PORT" >&2
    exit 64
fi
if [[ "$PORT" == "$PGPORT" ]]; then
    echo "[startup] HTTP PORT must not be PostgreSQL's port 5432. Set PORT=10000 in Render." >&2
    exit 64
fi

if [[ "$POSTGRES_PASSWORD" == "querymind_dev" || "$READONLY_DATABASE_PASSWORD" == "readonly_dev" ]]; then
    log "WARNING: development database credentials are in use. Set strong secrets for production."
fi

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

postgres_pid=
api_pid=

cleanup() {
    trap - EXIT INT TERM
    if [[ -n "$api_pid" ]]; then
        kill "$api_pid" 2>/dev/null || true
    fi
    if [[ -n "$postgres_pid" ]]; then
        kill "$postgres_pid" 2>/dev/null || true
    fi
    if [[ -n "$api_pid" ]]; then
        wait "$api_pid" 2>/dev/null || true
    fi
    if [[ -n "$postgres_pid" ]]; then
        wait "$postgres_pid" 2>/dev/null || true
    fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

log "Starting PostgreSQL on 127.0.0.1:5432 (internal only)."
/usr/local/bin/docker-entrypoint.sh postgres -p 5432 -c listen_addresses=127.0.0.1 &
postgres_pid=$!

log "Waiting for PostgreSQL's final TCP listener (first-run initialization may take time)."
postgres_ready=false
for ((attempt = 1; attempt <= 120; attempt++)); do
    if ! kill -0 "$postgres_pid" 2>/dev/null; then
        echo "[startup] PostgreSQL exited before becoming ready." >&2
        exit 1
    fi

    if pg_isready -h 127.0.0.1 -p 5432 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -t 1 >/dev/null 2>&1; then
        postgres_ready=true
        break
    fi

    if (( attempt % 10 == 0 )); then
        log "PostgreSQL still initializing (attempt $attempt/120)."
    fi
    sleep 1
done

if [[ "$postgres_ready" != true ]]; then
    echo "[startup] PostgreSQL did not become ready after 120 attempts." >&2
    exit 1
fi
log "PostgreSQL is ready."

# Apply the SQL and check seed state on restarts too, so existing storage stays compatible.
log "Applying schema and read-only role..."
/docker-entrypoint-initdb.d/01-schema.sh
log "Checking seed state..."
/docker-entrypoint-initdb.d/02-seed.sh

log "Starting FastAPI: 0.0.0.0:$PORT (app.main:app)."
cd /app/backend
/opt/venv/bin/uvicorn app.main:app \
    --host 0.0.0.0 \
    --port "$PORT" \
    --log-level info &
api_pid=$!

# A successful listener must be confirmed by the Uvicorn logs or an HTTP probe.
if wait -n -p exited_pid "$postgres_pid" "$api_pid"; then
    exit_status=0
else
    exit_status=$?
fi

if [[ "${exited_pid:-}" == "$postgres_pid" ]]; then
    echo "[startup] PostgreSQL exited unexpectedly (status $exit_status)." >&2
else
    echo "[startup] FastAPI exited unexpectedly (status $exit_status)." >&2
fi

if [[ "$exit_status" -eq 0 ]]; then
    exit_status=1
fi
exit "$exit_status"
