#!/usr/bin/env bash
# Kenza logical database backup (pg_dump, custom format).
#
# Credentials come ONLY from the environment. Never put a connection
# string, password, or token in this file, in git, or on the command line
# (command lines are visible in process listings).
#
# Required (one of):
#   DATABASE_URL   e.g. postgresql://postgres:<password>@<host>:5432/postgres
#                  Use the DIRECT connection or the SESSION pooler
#                  (port 5432). The transaction pooler (port 6543) breaks
#                  pg_dump. Keep the value in a secret store / CI secret /
#                  a chmod-600 env file outside the repo.
#   -- or the standard libpq variables: PGHOST PGPORT PGUSER PGDATABASE
#      plus PGPASSWORD or a ~/.pgpass file (chmod 600).
#
# Optional:
#   BACKUP_LABEL            label in the file name (default: manual)
#   BACKUP_OUT_DIR          output directory (default: ./backups, gitignored)
#   BACKUP_SCHEMAS          comma list (default: public)
#                           "all" dumps every schema in the database.
#   BACKUP_RETENTION_DAYS   delete kenza-*.dump older than this (default: 14,
#                           0 disables pruning)
#
# Usage:  bash scripts/db_backup.sh
# See docs/DATABASE_BACKUP_RESTORE.md for scheduling and restore drills.
set -euo pipefail

label="${BACKUP_LABEL:-manual}"
out_dir="${BACKUP_OUT_DIR:-./backups}"
schemas="${BACKUP_SCHEMAS:-public}"
retention_days="${BACKUP_RETENTION_DAYS:-14}"

if ! command -v pg_dump >/dev/null 2>&1; then
  echo "ERROR: pg_dump not found. Install PostgreSQL 17 client tools" >&2
  echo "       (the server major version; an older pg_dump refuses to dump it)." >&2
  exit 1
fi

# Connection target: DATABASE_URL if set, otherwise libpq env vars.
conn_args=()
if [ -n "${DATABASE_URL:-}" ]; then
  conn_args=(--dbname="$DATABASE_URL")
elif [ -n "${PGHOST:-}" ] && [ -n "${PGUSER:-}" ] && [ -n "${PGDATABASE:-}" ]; then
  conn_args=()
else
  echo "ERROR: set DATABASE_URL, or PGHOST/PGUSER/PGDATABASE (+PGPASSWORD or ~/.pgpass)." >&2
  echo "       Values must come from the environment/secret store, never from git." >&2
  exit 1
fi

schema_args=()
if [ "$schemas" != "all" ]; then
  IFS=',' read -ra schema_list <<< "$schemas"
  for schema in "${schema_list[@]}"; do
    schema_args+=(--schema="$schema")
  done
fi

mkdir -p "$out_dir"
timestamp="$(date -u +%Y%m%dT%H%M%SZ)"
dump_file="$out_dir/kenza-${label}-${timestamp}.dump"
tmp_file="${dump_file}.partial"

echo "Backing up schemas [$schemas] -> $dump_file"
# --no-owner/--no-privileges: a restore into a fresh Supabase project or a
# scratch database must not fail on roles that only exist in the source.
pg_dump "${conn_args[@]}" "${schema_args[@]}" \
  --format=custom \
  --no-owner \
  --no-privileges \
  --file="$tmp_file"

# Verify the archive is readable before calling it a backup.
pg_restore --list "$tmp_file" >/dev/null
mv "$tmp_file" "$dump_file"

if command -v sha256sum >/dev/null 2>&1; then
  (cd "$out_dir" && sha256sum "$(basename "$dump_file")" > "$(basename "$dump_file").sha256")
fi

size="$(du -h "$dump_file" | cut -f1)"
echo "OK: $dump_file ($size), archive listing verified."

if [ "$retention_days" != "0" ]; then
  find "$out_dir" -maxdepth 1 -name 'kenza-*.dump' -mtime "+$retention_days" -print -delete
  find "$out_dir" -maxdepth 1 -name 'kenza-*.dump.sha256' -mtime "+$retention_days" -delete
fi

echo "Reminder: copy the dump OFF this machine (encrypted) - a backup on the"
echo "same disk/account as the database is not a backup. Never commit dumps."
