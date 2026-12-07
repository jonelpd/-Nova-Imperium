#!/usr/bin/env bash
set -euo pipefail
# Only a disposable database. Refuse existing nova schema to avoid touching data.
: "${DATABASE_URL:?Set DATABASE_URL to a disposable PostgreSQL database}"
if [[ "$(psql "$DATABASE_URL" -XAt -v ON_ERROR_STOP=1 -c "select count(*) from pg_namespace where nspname='nova'")" != "0" ]]; then
  echo 'Refusing database with existing nova schema' >&2; exit 1
fi
root="$(cd "$(dirname "$0")/.." && pwd)"
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -f "$root/backend/schema.sql"
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -f "$root/backend/schema-test.sql"
