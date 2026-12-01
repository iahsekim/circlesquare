#!/usr/bin/env bash
# Builds a throwaway database, applies every migration, and runs the access
# tests. Fails if any test fails or if any test file prints no passing check.
#
# Needs a Postgres server you can reach with psql (PG* env vars, or defaults).
set -euo pipefail

cd "$(dirname "$0")/.."
DB="circlesquare_test_$$"
PSQL=(psql -X -v ON_ERROR_STOP=1 -q)

cleanup() { "${PSQL[@]}" -d postgres -c "drop database if exists ${DB}" >/dev/null 2>&1 || true; }
trap cleanup EXIT

"${PSQL[@]}" -d postgres -c "create database ${DB}"
"${PSQL[@]}" -d "$DB" -f supabase/tests/support/local_supabase_shim.sql

for f in supabase/migrations/*.sql; do
  echo "migration: $f"
  "${PSQL[@]}" -d "$DB" -f "$f"
done

"${PSQL[@]}" -d "$DB" -f supabase/tests/support/test_helpers.sql

total=0
for f in supabase/tests/[0-9]*.sql; do
  echo "test file: $f"
  out="$("${PSQL[@]}" -d "$DB" -f "$f" 2>&1)" || { echo "$out"; echo "FAILED: $f"; exit 1; }
  if grep -q "FAILED" <<<"$out"; then echo "$out"; exit 1; fi
  n="$(grep -c "ok - " <<<"$out" || true)"
  if [ "$n" -eq 0 ]; then echo "$out"; echo "FAILED: $f ran no checks"; exit 1; fi
  [ "${VERBOSE:-0}" = "1" ] && grep "ok - " <<<"$out"
  echo "  $n checks passed"
  total=$((total + n))
done
echo "database access tests: $total checks passed"
