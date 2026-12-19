#!/bin/bash
set -e

psql \
    --username "$POSTGRES_USER" \
    --dbname "$POSTGRES_DB" \
    --set ON_ERROR_STOP=1 \
    --set readonly_password="$READONLY_DATABASE_PASSWORD" \
    --file /app/db/init_readonly.sql
