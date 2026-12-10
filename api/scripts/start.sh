#!/bin/sh
# Apply any pending database migrations, then start the API.
# Exits before starting uvicorn if a migration fails, so the API never
# serves requests against an out-of-date schema.
# Cloud Run tells the container which port to listen on through PORT;
# locally (docker compose) it is unset and the API uses 8000.
set -e

alembic upgrade head

exec uvicorn app.main:app --host 0.0.0.0 --port "${PORT:-8000}" --proxy-headers --forwarded-allow-ips="*"
