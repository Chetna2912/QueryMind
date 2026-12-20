---
title: QueryMind
emoji: 📊
colorFrom: blue
colorTo: indigo
sdk: docker
app_port: 10000
pinned: false
---

# QueryMind

**Ask your PostgreSQL database a question in plain English and get back SQL, charts, and insights.**

QueryMind is a working natural-language analytics app. A user types a question such as *"Which products lost sales last month compared to the prior month?"*, and QueryMind figures out the right SQL, runs it safely, fixes its own mistakes, and returns an interactive chart with a plain-English explanation.

![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)
![Python](https://img.shields.io/badge/python-3.11%2B-blue.svg)
![Node](https://img.shields.io/badge/node-18%2B-brightgreen.svg)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16-336791.svg)

---

## Table of Contents

- [The Problem](#the-problem)
- [What QueryMind Does](#what-querymind-does)
- [Features](#features)
- [How It Works](#how-it-works)
- [Tech Stack](#tech-stack)
- [Project Structure](#project-structure)
- [Security](#security)
- [Getting Started](#getting-started)
- [Configuration](#configuration)
- [API Reference](#api-reference)
- [Evaluation](#evaluation)
- [Sample Prompts](#sample-prompts)
- [Troubleshooting](#troubleshooting)
- [License](#license)

---

## The Problem

Business data lives in databases, but most people who need answers from it can't write SQL. The usual workflow looks like this:

1. A product manager or analyst has a question ("Which products lost sales last month?").
2. They ask a data engineer, or wait in a reporting queue.
3. Someone writes SQL, exports a CSV, and builds a chart by hand.
4. The answer arrives hours or days later, and every follow-up question restarts the cycle.

Generic "text-to-SQL" tools help, but they have their own problems:

- **They guess at the schema**, producing queries that reference columns or tables that don't exist.
- **They fail silently or loudly** on the first error, leaving the user stuck.
- **They're unsafe**: LLM-generated SQL can modify or delete data if it isn't tightly controlled.
- **They're a black box**: users can't see how an answer was produced, so they can't trust it.

## What QueryMind Does

QueryMind removes the SQL barrier while keeping the database safe and the process transparent:

- Reads the **real database schema** through an MCP server, so queries are grounded in actual tables and columns.
- **Generates read-only SQL** from the question, plus a suggested chart type.
- **Self-corrects**: if a query errors or returns nothing, the exact error, the failing SQL, and the schema are fed back to the model for up to 3 retries.
- **Streams its reasoning live**, so users see every step (schema discovery, generation, execution, retries) as it happens.
- **Visualizes and explains** the result with an interactive chart and a plain-English insight.
- **Enforces safety** at both the database and application level, so only `SELECT` queries ever run.

## Features

- **Natural language to SQL** with validated, executable queries
- **Self-correcting agent loop** (up to 3 retries, every attempt logged)
- **Live reasoning trace** over Server-Sent Events (SSE)
- **Interactive charts** rendered with Recharts
- **Plain-English insights** summarizing each result
- **MCP tools** for table listing, schema inspection, and read-only execution, usable in-process or as a standalone stdio server
- **Schema explorer** in the UI
- **CSV data feed**: paste or upload CSV into core tables from the Data tab
- **Evaluation dashboard** backed by a 50-question benchmark (Pass@1 vs. self-correction)

## How It Works

```
 Question ──► Schema discovery ──► SQL generation ──► Execute ──► Synthesis ──► Insight + Chart
                (MCP tools)          (LLM)            │   ▲        (LLM)
                                                      │   │
                                                 error / empty
                                                      │   │
                                                      ▼   │
                                              Self-correct (max 3 retries)
```

1. **Schema discovery:** `list_tables` and `get_table_schema` are called for the core tables.
2. **SQL generation:** the LLM returns SQL and a chart configuration.
3. **Execute and self-correct:** on a Postgres error, guardrail violation, or empty result, the exact error, the failing SQL, and the schema go back to the model. Up to `MAX_RETRIES` attempts, all logged.
4. **Synthesis:** the final step produces insight text and the Recharts config shown in the UI.

## Tech Stack

| Layer | Technologies |
| --- | --- |
| **Frontend** | React 18, TypeScript, Vite, Tailwind CSS, Recharts, Framer Motion |
| **Backend** | Python, FastAPI, asyncio, Server-Sent Events (SSE) |
| **AI / LLM** | OpenRouter-compatible API (default model `z-ai/glm-5.3:free`) |
| **Tooling protocol** | Model Context Protocol (MCP) Python SDK (FastMCP) |
| **Database** | PostgreSQL 16 with a dedicated read-only role |
| **Infrastructure** | Docker Compose |
| **Evaluation** | Python benchmark harness (50 questions, Pass@1 vs. self-correction) |

## Project Structure

```
QueryMind/
├── db/            PostgreSQL 16 via Docker Compose, read-only role (init_readonly.sql), seed_data.py
├── mcp_server/    FastMCP tools (list_tables, get_table_schema, execute_readonly_query) + SQL guardrails
├── backend/       FastAPI app, agent orchestrator, SSE streaming, CSV ingest endpoints
├── frontend/      React UI: query workspace, schema explorer, data feed, evaluation dashboard
├── eval/          questions.json (50 questions), run_eval.py, generated reports
├── .env.example
└── README.md
```

| Directory | Responsibility |
| --- | --- |
| `/db` | Runs the database, creates the read-only role, and seeds about 14 months of e-commerce/SaaS data (`regions`, `categories`, `products`, `customers`, `orders`, `order_items`) |
| `/mcp_server` | Exposes schema and query tools to the agent and enforces SQL guardrails |
| `/backend` | Orchestrates the agent loop, streams steps to the client, and serves the API |
| `/frontend` | The user-facing app: ask questions, watch the trace, view charts, ingest data |
| `/eval` | Measures accuracy and how much self-correction improves it |

## Security

QueryMind executes LLM-generated SQL, so protections are layered:

| Layer | Protection |
| --- | --- |
| Database | Analytics queries use a role (`querymind_readonly`) with `SELECT` only |
| Application | Rejects anything that isn't a `SELECT` |
| Application | Rejects multi-statement SQL |
| Application | Injects `LIMIT 500` (configurable via `DEFAULT_QUERY_LIMIT`) |
| Database session | Enforces a 10 s `statement_timeout` (configurable) |

> **Note:** The CSV ingest feature writes to the database using `DATABASE_URL` (the admin user). Analytics queries never use this connection. If you deploy QueryMind, restrict or disable the ingest endpoints.

## Getting Started

### Run as a Docker service (Render or Hugging Face Spaces)

The Docker image builds and serves the frontend and API together with a local PostgreSQL database. PostgreSQL schema setup is safe to repeat, and demo data is seeded once; an interrupted seed is retried on the next start without leaving partial rows. PostgreSQL listens only on the container's loopback interface at port `5433`; FastAPI starts after `pg_isready` confirms it is ready and listens on `0.0.0.0` using the service's `PORT` (default `10000`). Render sets `PORT=5432` to match the port exposed by the PostgreSQL base image; on Render this is the HTTP port, not PostgreSQL. Render checks FastAPI at `/health`, and PostgreSQL remains private. Database files are ephemeral unless the host is configured with persistent storage for PostgreSQL's data directory.

Set `OPENROUTER_API_KEY` as a secret in your hosting provider to enable natural-language queries. For production, also provide `POSTGRES_PASSWORD` and `READONLY_DATABASE_PASSWORD`; the application connection URLs are derived from these values unless explicitly set. Keep any explicitly configured `DATABASE_URL` and `READONLY_DATABASE_URL` pointed at this PostgreSQL database with matching credentials. The app and database can start without the OpenRouter key, but query generation requires it. The default model is the free OpenRouter model `z-ai/glm-5.3:free`; free model availability and rate limits are controlled by OpenRouter.

### Run locally

### Prerequisites

- Docker Desktop / Docker Compose
- Python 3.11+
- Node.js 18+
- An [OpenRouter API key](https://openrouter.ai/keys) (free models are subject to provider availability and rate limits)

### 1. Database

```bash
cd db
cp .env.example .env
docker compose up -d
pip install -r requirements.txt
python seed_data.py
```

### 2. MCP server (optional, standalone)

By default the API uses **in-process** MCP tools (`MCP_MODE=local`), so this step is optional. To run the MCP server over stdio:

```bash
cd mcp_server
cp .env.example .env
pip install -r requirements.txt
python server.py
```

Run the guardrail unit tests (no database required):

```bash
python test_guardrails.py
```

### 3. Backend API

```bash
cd backend
cp .env.example .env
# Edit .env and set OPENROUTER_API_KEY
pip install -r requirements.txt
uvicorn app.main:app --reload --port 8000
```

Health check: <http://127.0.0.1:8000/health>

### 4. Frontend

```bash
cd frontend
cp .env.example .env
npm install
npm run dev
```

Open <http://localhost:5173>. Vite proxies `/api` to the backend.

## Configuration

Each package has its own `.env.example`. Common settings:

| Variable | Purpose | Default |
| --- | --- | --- |
| `DATABASE_URL` | Admin connection URL, used for seeding and CSV ingest (`querymind` user) | n/a |
| `READONLY_DATABASE_URL` | Connection URL for app/MCP queries (`querymind_readonly`) | n/a |
| `OPENROUTER_API_KEY` | OpenRouter API key | n/a |
| `OPENAI_BASE_URL` | OpenAI-compatible API endpoint | `https://openrouter.ai/api/v1` |
| `OPENAI_MODEL` | Model for SQL generation and synthesis | `z-ai/glm-5.3:free` |
| `MCP_MODE` | `local` (in-process) or `stdio` (separate MCP server) | `local` |
| `MAX_RETRIES` | Self-correction attempts | `3` |
| `STATEMENT_TIMEOUT_MS` | Query timeout in milliseconds | `10000` |
| `DEFAULT_QUERY_LIMIT` | Row cap injected into queries | `500` |
| `VITE_API_BASE` | Frontend API origin (empty = same-origin / Vite proxy) | empty |

> Never commit your `.env` files.

## API Reference

| Method | Endpoint | Description |
| --- | --- | --- |
| `GET` | `/health` | Health check |
| `POST` | `/api/query` | Run the agent synchronously and return the final result |
| `POST` | `/api/query/stream` | Run the agent and stream `step` and `result` events over SSE |
| `GET` | `/api/schema` | Schema explorer payload |
| `GET` | `/api/ingest/tables` | List writable tables for the Data Feed |
| `POST` | `/api/ingest/preview` | Preview a CSV before ingesting |
| `POST` | `/api/ingest/rows` | Insert pasted CSV rows |
| `POST` | `/api/ingest/upload` | Upload a CSV file |
| `GET` | `/api/eval/results` | Serve `eval/eval_results.json` when present |

## Evaluation

The `/eval` directory contains a 50-question benchmark that measures how much self-correction improves accuracy over single-shot generation (Pass@1). It requires a seeded database and `OPENROUTER_API_KEY`.

```bash
cd eval
cp .env.example .env      # or reuse backend/.env
pip install -r requirements.txt

# Validate the golden SQL only
python run_eval.py --validate-only

# Full 50-question before/after benchmark
python run_eval.py

# Smoke test on a subset
python run_eval.py --limit 5
```

**Outputs**

- `eval/eval_results.json`: consumed by the Evaluation dashboard tab
- `eval/eval_report.md`: Markdown accuracy report

## Sample Prompts

- Which products lost sales last month compared to the prior month?
- Top 5 regions by revenue growth QoQ
- Average order value by sales channel over the last 90 days
- What is the customer plan mix by region?

## Troubleshooting

| Problem | Fix |
| --- | --- |
| Backend can't connect to the database | Check `docker compose ps` in `/db` and verify the URLs in `backend/.env` |
| Queries fail with permission errors | Confirm `init_readonly.sql` ran and `READONLY_DATABASE_URL` uses `querymind_readonly` |
| Auth errors from the LLM | Check `OPENROUTER_API_KEY` in `backend/.env` |
| Frontend can't reach the API | Make sure the backend is on port `8000`, or set `VITE_API_BASE` |
| Queries time out | Raise `STATEMENT_TIMEOUT_MS`, or narrow the question |

## License

Released under the MIT License.