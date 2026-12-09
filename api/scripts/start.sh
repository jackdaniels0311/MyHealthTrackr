#!/bin/sh
# Apply any pending database migrations, then start the API.
# Exits before starting uvicorn if a migration fails, so the API never
# serves requests against an out-of-date schema.
set -e

alembic upgrade head

exec uvicorn app.main:app --host 0.0.0.0 --port 8000 --proxy-headers --forwarded-allow-ips="*"
