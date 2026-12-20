FROM node:22-alpine AS frontend

WORKDIR /app/frontend
COPY frontend/package.json frontend/package-lock.json ./
RUN npm ci
COPY frontend/ ./
RUN npm run build

FROM postgres:16-bookworm

RUN apt-get update \
    && apt-get install -y --no-install-recommends python3 python3-venv \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY backend/requirements.txt /app/backend/requirements.txt
RUN python3 -m venv /opt/venv \
    && /opt/venv/bin/pip install --no-cache-dir -r /app/backend/requirements.txt

COPY backend/ /app/backend/
COPY mcp_server/ /app/mcp_server/
COPY db/seed_data.py /app/db/seed_data.py
COPY db/init_readonly.sql /app/db/init_readonly.sql
COPY deploy/01-schema.sh /docker-entrypoint-initdb.d/01-schema.sh
COPY deploy/02-seed.sh /docker-entrypoint-initdb.d/02-seed.sh
COPY --from=frontend /app/frontend/dist /app/frontend/dist
COPY deploy/start-space.sh /usr/local/bin/start-space

RUN chmod +x /docker-entrypoint-initdb.d/01-schema.sh \
    /docker-entrypoint-initdb.d/02-seed.sh \
    /usr/local/bin/start-space

ENV POSTGRES_USER=querymind \
    POSTGRES_DB=querymind \
    PGPORT=5433 \
    PYTHONPATH=/app/backend \
    PYTHONUNBUFFERED=1 \
    PORT=10000

# The postgres base exposes 5432, which Render uses for HTTP. PostgreSQL runs
# privately on 5433; other hosts can use the default HTTP port 10000.
EXPOSE 10000

ENTRYPOINT ["/usr/local/bin/start-space"]
CMD ["postgres"]
