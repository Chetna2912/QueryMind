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
COPY db/init_readonly.sql /docker-entrypoint-initdb.d/01-schema.sql
COPY deploy/02-seed.sh /docker-entrypoint-initdb.d/02-seed.sh
COPY --from=frontend /app/frontend/dist /app/frontend/dist
COPY deploy/start-space.sh /usr/local/bin/start-space

RUN chmod +x /docker-entrypoint-initdb.d/02-seed.sh /usr/local/bin/start-space

ENV POSTGRES_USER=querymind \
    POSTGRES_PASSWORD=querymind_dev \
    POSTGRES_DB=querymind \
    READONLY_DATABASE_URL=postgresql://querymind_readonly:readonly_dev@localhost:5432/querymind \
    DATABASE_URL=postgresql://querymind:querymind_dev@localhost:5432/querymind \
    PYTHONPATH=/app/backend

EXPOSE 7860

CMD ["/usr/local/bin/start-space"]
