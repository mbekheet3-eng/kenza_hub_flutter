# Database backup & restore (Kenza / Supabase)

Status at writing (2026-12-11): neither Supabase project has a usable
managed backup to rely on — checked on TEST (`kenza-hub-test`): backups
list empty, PITR off. The free plan has no automatic backups, so until
the plan changes, **these scripts are the backup**. PROD holds real
customers; a manual, tested logical backup is a launch blocker.

## What is backed up, and what is not

`scripts/db_backup.sh` runs `pg_dump` (custom format) with credentials
taken **only from environment variables**. Nothing secret lives in this
repo: no connection strings, no passwords, no tokens.

- Default schemas: `public` (all Kenza tables, RLS policies, functions).
- `BACKUP_SCHEMAS=public,auth,storage` also dumps Supabase auth users and
  storage metadata. `BACKUP_SCHEMAS=all` dumps every schema.
- **Not** in a pg_dump: Storage object *files* (product/message images),
  Edge Function code/secrets, Auth provider settings, Realtime config.
  Images need a separate copy (Supabase Storage download / S3-compatible
  sync); function code is in git, secrets are re-entered by hand.
- Dumps are written to `./backups/` (gitignored) with a `.sha256` sidecar,
  verified with `pg_restore --list`, and pruned after
  `BACKUP_RETENTION_DAYS` (default 14).

## One-time setup (owner only — needs the database password)

1. Install PostgreSQL **17** client tools (`pg_dump`, `pg_restore`,
   `psql`). An older `pg_dump` refuses to dump a newer server.
2. Get the connection string from Supabase Dashboard → Project Settings →
   Database. Use the **direct** connection or the **session pooler**
   (port 5432). The transaction pooler (port 6543) breaks `pg_dump`.
   Note: direct connections are IPv6-only on some plans; the session
   pooler works over IPv4.
3. Store it outside git, e.g. `~/.config/kenza/backup.env` (chmod 600):

   ```sh
   DATABASE_URL=postgresql://postgres:<password>@<host>:5432/postgres
   BACKUP_LABEL=prod
   BACKUP_SCHEMAS=public,auth,storage
   ```

   Never paste this value into chat, issues, or commits. If it ever
   leaks, reset the database password in the dashboard immediately.

## Run a backup

```sh
set -a; . ~/.config/kenza/backup.env; set +a
bash scripts/db_backup.sh
```

Then copy the `.dump` **off the machine, encrypted** (e.g. `age` or
`gpg -c`, then upload to storage that is not the same account as the
database). A dump sitting next to the database it protects is not a
backup. Keep at least: daily × 14, weekly × 4, one pre-launch snapshot.

## Schedule it

Pick one; both read the secret from the environment/secret store only.

Cron on an always-on machine (03:30 Africa/Cairo daily):

```cron
30 3 * * *  cd /path/to/kenza_hub_flutter && set -a && . ~/.config/kenza/backup.env && set +a && bash scripts/db_backup.sh >> ~/kenza-backup.log 2>&1
```

GitHub Actions (example only — **not** added as a workflow yet; adding it
needs the `KENZA_PROD_DATABASE_URL` repository secret created by the
owner, and a decision on where the artifact is stored, because workflow
artifacts are downloadable by anyone with repo access):

```yaml
name: DB backup (example)
on:
  schedule: [{ cron: "30 1 * * *" }]   # 03:30 Cairo (UTC+2)
  workflow_dispatch:
permissions: { contents: read }
jobs:
  backup:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Install PostgreSQL 17 client
        run: sudo apt-get update && sudo apt-get install -y postgresql-client-17
      - name: Dump
        env:
          DATABASE_URL: ${{ secrets.KENZA_PROD_DATABASE_URL }}
          BACKUP_LABEL: prod
          BACKUP_SCHEMAS: public,auth,storage
        run: bash scripts/db_backup.sh
      # TODO(owner): encrypt + upload to off-account storage here.
      # Do NOT upload the raw dump as a workflow artifact.
```

Alerting: a silent backup failure is the classic failure mode. Whatever
scheduler is chosen must notify on failure (Actions failure email, or a
cron wrapper that pings on non-zero exit), and someone must eyeball the
log/artifact weekly.

## Restore-test drill (monthly, and before launch)

An untested backup is a hope. Drill into a **scratch** database — a
throwaway Supabase project, or local Postgres 17 in Docker:

```sh
# 1. Verify-only (safe anywhere):
bash scripts/db_restore_test.sh backups/kenza-prod-<timestamp>.dump

# 2. Full restore into scratch:
RESTORE_TEST_DATABASE_URL=postgresql://postgres:<pw>@<scratch-host>:5432/postgres \
RESTORE_TEST_CONFIRM=restore-test \
  bash scripts/db_restore_test.sh backups/kenza-prod-<timestamp>.dump
```

The script refuses to run if the target equals `DATABASE_URL` or the
confirm variable is missing, restores with `--exit-on-error`, then prints
table/row-count sanity checks (`products`, `product_orders`, `profiles`).
Compare counts against the source at dump time; then drop the scratch DB.

### Drill log

| Date | Dump file | Restored into | Counts OK? | By |
|---|---|---|---|---|
| _none yet — first drill is a launch blocker_ | | | | |

## Real disaster restore (summary)

1. Create a fresh Supabase project (same region, eu-central-1).
2. Restore the newest good dump with `pg_restore --no-owner
   --no-privileges` (expect some errors on Supabase-internal objects if
   `auth`/`storage` were included; restore `public` first, then decide).
3. Re-apply any migrations newer than the dump (git `supabase/migrations`).
4. Restore Storage files from their separate copy; re-enter Edge Function
   secrets; re-check Auth providers/redirect URLs.
5. Point the app build at the new project URL/keys, smoke-test login,
   listing, order, payment webhook — in that order.

## Rules

- No PROD writes from backup work: `pg_dump` is read-only.
- TEST first: prove the whole flow (backup + restore drill) on
  `kenza-hub-test` before scheduling PROD.
- Rotate the database password if a connection string is ever exposed.
- Revisit when the Supabase plan changes: paid plans add daily managed
  backups / PITR, which complement — not replace — an off-account copy.
