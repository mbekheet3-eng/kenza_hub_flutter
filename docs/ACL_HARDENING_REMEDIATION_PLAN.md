# Public Schema ACL Hardening — Remediation Plan

**Status:** Prepared for review only. Not applied to Supabase Live.
**Project:** `mxdcfewkajwvtwtjoeia` (eu-central-1)
**Branch:** `phase-1/prelaunch-critical-fixes`

## 1. Confirmed live finding

Live PostgreSQL version: **17.11**.

The `pg_default_acl` catalog contains default table ACLs for objects created by both `postgres` and `supabase_admin` in schema `public`:

```
{postgres=arwdDxtm/owner, anon=arwdDxtm/owner,
 authenticated=arwdDxtm/owner, service_role=arwdDxtm/owner}
```

The privilege letters include:
- `D`: TRUNCATE
- `x`: REFERENCES
- `t`: TRIGGER
- `m`: MAINTAIN (PostgreSQL 17)

Live checks confirmed these excessive privileges are present on existing tables as well. In particular, authenticated has MAINTAIN on 10 tables; anon has MAINTAIN on `gender_change_requests`, `product_variants`, and `search_synonyms`. Prior table ACL checks also confirmed TRUNCATE/REFERENCES/TRIGGER on multiple tables, including `seller_pickup_addresses`.

RLS does not protect TRUNCATE or MAINTAIN. These grants are unnecessary for the mobile application's ordinary row-level operations.

## 2. Recommended narrowly scoped first remediation

Remove only the non-row-level privileges from existing public tables and from future table defaults, while preserving SELECT/INSERT/UPDATE/DELETE grants and all RLS policies:

```sql
REVOKE TRUNCATE, REFERENCES, TRIGGER, MAINTAIN
ON ALL TABLES IN SCHEMA public
FROM anon, authenticated;

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
REVOKE TRUNCATE, REFERENCES, TRIGGER, MAINTAIN
ON TABLES FROM anon, authenticated;

ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public
REVOKE TRUNCATE, REFERENCES, TRIGGER, MAINTAIN
ON TABLES FROM anon, authenticated;
```

This does not change service_role grants, existing row-level CRUD grants, RLS policies, functions, triggers, or data.

### Important limitation

The current default ACL also grants row-level CRUD privileges (`SELECT/INSERT/UPDATE/DELETE`) to anon/authenticated for future tables. This first remediation intentionally leaves those defaults unchanged to avoid silently breaking existing migration assumptions. A second, separate least-privilege project should inventory explicit grants for every table and then remove broad default CRUD grants, after compatibility tests.

## 3. Validation required before and after application

### Before
Capture a complete per-table privilege matrix for anon, authenticated, and service_role across:
- SELECT
- INSERT
- UPDATE
- DELETE
- TRUNCATE
- REFERENCES
- TRIGGER
- MAINTAIN

Capture `pg_default_acl` for `postgres` and `supabase_admin` in `public`.

### After
For every ordinary/partitioned table in `public`, assert:
- `has_table_privilege('anon', table_oid, 'TRUNCATE') = false`
- `has_table_privilege('authenticated', table_oid, 'TRUNCATE') = false`
- same false assertions for REFERENCES, TRIGGER, MAINTAIN.

Assert default ACLs for both object-creating roles no longer grant those four privileges to anon/authenticated.

Compare SELECT/INSERT/UPDATE/DELETE privilege results before and after; they must be unchanged. Confirm service_role grants are unchanged. Re-run Supabase security and performance advisors.

### Application smoke tests
Using real test accounts and non-production test records:
1. Public browse and category/search reads.
2. Authenticated profile and seller pickup address read/write.
3. Favorites create/delete.
4. Conversation/message send and read.
5. Notification read/update.
6. Product create/edit and image upload.
7. Offer create/counter/withdraw/accept.
8. Order create/cancel/complete and delivery snapshot path.
9. Admin-only gender-change and search-synonym workflows.

No production data mutation should be used as a smoke test.

## 4. Rollback

If a legitimate application workflow fails after the change, restore only the specific required privilege for the specific table/role after documenting the failing workflow and its owner. Do not restore broad ALL TABLES grants.

## 5. Execution controls

- Create the migration through the Supabase CLI in the repository's normal workflow; do not manually invent a migration timestamp.
- Run it against a disposable/development database first.
- Review the generated migration and its privilege diff.
- Apply to Live only after the owner approves the exact migration and validation plan.
- Do not run `supabase db push` against Live while migration source/content drift remains unresolved.
- No Live ACL/default-privilege change has been made as part of this preparation.
