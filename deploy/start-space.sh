#!/bin/bash
set -e

/usr/local/bin/docker-entrypoint.sh postgres &
postgres_pid=$!
api_pid=

cleanup() {
    if [ -n "$api_pid" ]; then
        kill "$api_pid" 2>/dev/null || true
    fi
    kill "$postgres_pid" 2>/dev/null || true
    wait "$postgres_pid" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

until pg_isready -h 127.0.0.1 -U querymind -d querymind >/dev/null 2>&1; do
    if ! kill -0 "$postgres_pid" 2>/dev/null; then
        echo "PostgreSQL exited before becoming ready" >&2
        exit 1
    fi
    sleep 1
done

cd /app/backend
/opt/venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 7860 &
api_pid=$!

wait -n "$postgres_pid" "$api_pid"
