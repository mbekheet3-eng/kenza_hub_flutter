#!/usr/bin/env bash
# Kenza restore TEST: prove a backup actually restores, into a scratch
# database only. An untested backup is a hope, not a backup.
#
# Usage:
#   bash scripts/db_restore_test.sh <dump-file>            # verify only
#   RESTORE_TEST_DATABASE_URL=postgresql://.../scratch \
#   RESTORE_TEST_CONFIRM=restore-test \
#     bash scripts/db_restore_test.sh <dump-file>          # + real restore
#
# Safety rails:
#   * Without RESTORE_TEST_DATABASE_URL this only lists/verifies the archive.
#   * The restore target must differ from DATABASE_URL (the source).
#   * RESTORE_TEST_CONFIRM=restore-test must be set explicitly, every time.
#   * The target database is expected to be EMPTY/scratch: objects are
#     dropped and recreated (--clean --if-exists). Never point this at
#     production or at the TEST project you still need.
set -euo pipefail

dump_file="${1:-}"
if [ -z "$dump_file" ] || [ ! -f "$dump_file" ]; then
  echo "Usage: bash scripts/db_restore_test.sh <dump-file>" >&2
  exit 1
fi
for tool in pg_restore psql; do
  command -v "$tool" >/dev/null 2>&1 || { echo "ERROR: $tool not found (PostgreSQL 17 client tools)." >&2; exit 1; }
done

echo "== Archive check: $dump_file"
pg_restore --list "$dump_file" | tail -n +1 | head -20
objects="$(pg_restore --list "$dump_file" | grep -vc '^;')"
echo "Archive readable, $objects TOC entries."

if [ -f "${dump_file}.sha256" ] && command -v sha256sum >/dev/null 2>&1; then
  (cd "$(dirname "$dump_file")" && sha256sum -c "$(basename "$dump_file").sha256")
fi

if [ -z "${RESTORE_TEST_DATABASE_URL:-}" ]; then
  echo "Verify-only mode (no RESTORE_TEST_DATABASE_URL): archive is readable."
  echo "For a full drill, set RESTORE_TEST_DATABASE_URL to a SCRATCH database"
  echo "and RESTORE_TEST_CONFIRM=restore-test. See docs/DATABASE_BACKUP_RESTORE.md."
  exit 0
fi

if [ "${RESTORE_TEST_CONFIRM:-}" != "restore-test" ]; then
  echo "ERROR: refusing to restore. Set RESTORE_TEST_CONFIRM=restore-test" >&2
  echo "       only after confirming the target is a disposable scratch DB." >&2
  exit 1
fi
if [ -n "${DATABASE_URL:-}" ] && [ "$RESTORE_TEST_DATABASE_URL" = "$DATABASE_URL" ]; then
  echo "ERROR: restore target equals DATABASE_URL (the source). Refusing." >&2
  exit 1
fi

echo "== Restoring into scratch target (host/db only, no credentials printed)"
pg_restore --dbname="$RESTORE_TEST_DATABASE_URL" \
  --clean --if-exists --no-owner --no-privileges \
  --exit-on-error "$dump_file"
echo "Restore finished without errors."

echo "== Sanity checks (row counts; missing tables report as MISSING)"
psql "$RESTORE_TEST_DATABASE_URL" -v ON_ERROR_STOP=1 -At <<'SQL'
SELECT 'tables_in_public=' || count(*) FROM pg_tables WHERE schemaname = 'public';
SELECT 'products=' || CASE WHEN to_regclass('public.products') IS NULL THEN 'MISSING'
  ELSE (SELECT count(*)::text FROM public.products) END;
SELECT 'product_orders=' || CASE WHEN to_regclass('public.product_orders') IS NULL THEN 'MISSING'
  ELSE (SELECT count(*)::text FROM public.product_orders) END;
SELECT 'profiles=' || CASE WHEN to_regclass('public.profiles') IS NULL THEN 'MISSING'
  ELSE (SELECT count(*)::text FROM public.profiles) END;
SQL
echo "OK: restore test passed. Record the date + dump name in the drill log"
echo "(docs/DATABASE_BACKUP_RESTORE.md). Drop the scratch database when done."
