# Kenza — Supabase Security Advisor Review (2026-11-29)

> Read-only review of the live project. No database, Auth, RLS, grant, or function settings were changed.

## Summary

The current Supabase Security Advisor reports three categories:

1. Two RLS-enabled tables with no policies.
2. Fourteen SECURITY DEFINER functions executable by `authenticated`.
3. Leaked Password Protection disabled.

These are not fourteen confirmed vulnerabilities. Each callable SECURITY DEFINER function must be assessed by its body, grants, and intended client/server call path.

## Finding A — RLS enabled, no policies (2 tables)

| Table | anon privileges | authenticated privileges | service_role |
|---|---|---|---|
| `product_moderation` | No SELECT/INSERT | No SELECT/INSERT/UPDATE | SELECT/INSERT/UPDATE allowed |
| `push_notification_deliveries` | No SELECT/INSERT | No SELECT/INSERT/UPDATE | SELECT/INSERT/UPDATE allowed |

**Assessment:** These appear intentionally server-only. With RLS enabled, no policies, and no anon/authenticated table privileges, client access is blocked. Do not add client policies just to silence the advisor. Revisit only if a documented client workflow needs access.

## Finding B — SECURITY DEFINER functions executable by authenticated (14)

The advisor confirms all fourteen are callable by `authenticated` and not by `anon`. Live function bodies were inspected for caller identity/ownership/admin checks.

| Function | Observed guard / purpose | Initial assessment |
|---|---|---|
| `cancel_accepted_order` | Requires auth.uid() to be buyer or seller on the specified order; validates role-specific reason and accepted state | Intended authenticated action; keep guarded |
| `consume_ai_usage_attempt` | Requires auth.uid(); validates service/model/request fields; usage is scoped to auth.uid() | Intended per-user quota operation; verify Edge Function call path and rate-limit behavior |
| `counter_product_offer` | Requires auth.uid() and verifies caller is seller on the pending offer | Intended seller action |
| `deactivate_device_token` | Requires auth.uid(); updates only matching user_id + token | Intended owner action |
| `finish_ai_usage_attempt` | Requires auth.uid(); updates only the caller's matching usage event | Intended per-user completion operation; verify Edge Function call path |
| `grant_kenza_admin` | Requires caller to be authenticated super-admin | Sensitive admin operation; keep restricted by internal check and test negative cases |
| `is_kenza_admin` | Returns whether auth.uid() is an active admin | Caller-scoped helper used by admin checks/policies; authenticated execution is expected |
| `is_kenza_super_admin` | Returns whether auth.uid() is active super-admin | Caller-scoped helper; authenticated execution is expected |
| `register_device_token` | Requires auth.uid(); token validated and associated with caller | Intended owner action |
| `request_order_postponement` | Requires auth.uid() to be order buyer; validates hold state and limits | Intended buyer action |
| `respond_order_postponement` | Requires auth.uid() to be order seller; validates active request | Intended seller action |
| `review_pro_seller_request` | Requires auth.uid() and is_kenza_admin(); validates pending request and decision | Intended admin action; keep restricted and test non-admin denial |
| `revoke_kenza_admin` | Requires auth.uid() and is_kenza_super_admin(); prevents self-revocation | Sensitive admin operation; keep restricted and test negative cases |
| `submit_pro_seller_request` | Requires auth.uid(); creates request only for caller and validates fields | Intended authenticated action |

**Assessment:** No function in this sample was found callable by `anon`. The inspected bodies contain caller/ownership/admin checks appropriate to their intended workflows. The advisor is a useful warning because SECURITY DEFINER bypasses RLS; it is not sufficient reason to revoke all fourteen. Revoking them blindly would break app operations and admin policy checks.

**Follow-up tests required:** authenticated user A must not access user B's order/token/AI usage; non-admin must not grant/revoke admins or review Pro Seller requests; buyer/seller role restrictions must be tested for order and offer operations. Also verify the two AI RPCs are only called from the intended Edge Functions and cannot be abused for unmetered work.

## Finding C — Leaked Password Protection disabled

Supabase Auth currently reports this setting disabled. Enabling it improves password hygiene but changes Auth behavior by rejecting passwords known to be compromised. The available connected Supabase actions do not expose this Auth setting, so it was not changed here.

**Owner action:** enable Leaked Password Protection in Supabase Dashboard → Authentication → Security / Password Security, then test sign-up and password-change flows. Do not claim this is enabled until verified in the dashboard/advisor.

## Finding D — Multiple permissive RLS policies (7 advisor findings)

The policy definitions were inspected directly. Most overlap is intentional because separate policies represent separate actors or public-vs-owner/admin visibility:

- `product_offers` UPDATE: buyer withdrawal and seller response are different actor/status transitions; keep separate.
- `product_orders` UPDATE: buyer cancel, buyer completion, and seller response are different transitions; keep separate.
- `seller_reviews` SELECT: public reads published reviews; participants/admins can read their own records including non-public states; keep separate.
- `seller_verifications` SELECT: seller/admin request visibility and public verified-badge visibility have different scopes; keep separate.
- `service_areas` SELECT: public reads active areas while admins read all areas; keep separate.
- `stores` SELECT: **three policies overlap**. The broad policy already permits active stores publicly and owner/admin access; the additional owner/admin policy and public-active policy appear semantically redundant. This is a safe candidate for a cleanup migration after confirming no policy-specific behavior is relied on.

No policy was changed in Live. The stores cleanup requires a new migration and post-change role tests.

## Performance advisor items — separate from security

- Eight foreign keys are reported without covering indexes. Review exact FK columns and existing indexes before adding any index; create a new migration for approved changes.
- Twenty-one indexes are reported unused. Low traffic and recently created indexes can explain this; do not drop them based only on the advisor snapshot.
- Do not combine policies merely to reduce advisor counts; preserve actor, ownership, audience, and admin semantics.

## Safe remediation rule

No production grants, RLS policies, function privileges/bodies, Auth settings, or indexes were changed in this review. Any approved production change must first have a new migration or documented Auth-setting change, be reviewed, applied only with owner approval, and then verified with positive and negative role tests plus fresh Supabase Advisors.


## Finding E — Excess table grants and unsafe default privileges (new live ACL audit)

A direct PostgreSQL privilege audit found broader table privileges than the migration intent suggests. RLS is enabled on the listed tables, but **TRUNCATE is not governed by RLS**. This is a real database-role privilege and should not be left granted to app roles, even though PostgREST does not expose a normal table endpoint for TRUNCATE.

### Confirmed current grants

| Table | anon | authenticated | RLS |
|---|---|---|---|
| `conversations` | No table privileges | TRUNCATE, REFERENCES, TRIGGER in addition to row-level CRUD grants | Enabled |
| `favorites` | No table privileges | TRUNCATE, REFERENCES, TRIGGER in addition to row-level CRUD grants | Enabled |
| `gender_change_requests` | All table privileges including TRUNCATE | All table privileges including TRUNCATE | Enabled |
| `messages` | No table privileges | TRUNCATE, REFERENCES, TRIGGER in addition to row-level SELECT/INSERT grants | Enabled |
| `notifications` | No table privileges | TRUNCATE, REFERENCES, TRIGGER in addition to row-level SELECT/UPDATE grants | Enabled |
| `product_offers` | No table privileges | REFERENCES, TRIGGER (no TRUNCATE) | Enabled |
| `product_orders` | No table privileges | REFERENCES, TRIGGER (no TRUNCATE) | Enabled |
| `product_variants` | SELECT, REFERENCES, TRIGGER | REFERENCES, TRIGGER in addition to intended row-level grants | Enabled |
| `search_synonyms` | All table privileges including TRUNCATE | All table privileges including TRUNCATE | Enabled |
| `seller_pickup_addresses` | No table privileges | All table privileges including TRUNCATE | Enabled |

The RLS policy review shows that `anon` has no row policies on `gender_change_requests`, and only an active-row SELECT policy on `search_synonyms`; the admin write policies on the latter target `authenticated`. Thus the broad table grants do not automatically bypass those row policies for ordinary SELECT/INSERT/UPDATE/DELETE, but TRUNCATE is outside RLS.

### Root cause

Live `pg_default_acl` contains default table ACLs granting `arwdDxtm` (ALL TABLE PRIVILEGES) to both `anon` and `authenticated` for objects created by both `postgres` and `supabase_admin` in `public`. The seller pickup-address migration's explicit GRANT of only SELECT/INSERT/UPDATE/DELETE did not remove the pre-existing default grants for `authenticated`; the live ACL still contains `arwdDxtm`.

### Required remediation proposal — NOT APPLIED

1. Generate a new migration using the Supabase CLI (do not hand-invent the migration filename).
2. Revoke `TRUNCATE`, `REFERENCES`, and `TRIGGER` from `anon` and `authenticated` on all existing tables in `public`.
3. Revoke those same privileges from the default table ACLs for future tables created by both `postgres` and `supabase_admin` in `public`.
4. Preserve the existing SELECT/INSERT/UPDATE/DELETE grants and all RLS policies until each app workflow has been mapped; do not use a blanket revoke that could break Data API access.
5. Re-query `has_table_privilege` for every public table and test intended anon/authenticated app flows after applying.

Example SQL shape for review only (not run):
```sql
REVOKE TRUNCATE, REFERENCES, TRIGGER ON ALL TABLES IN SCHEMA public
  FROM anon, authenticated;

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE TRUNCATE, REFERENCES, TRIGGER ON TABLES FROM anon, authenticated;

ALTER DEFAULT PRIVILEGES FOR ROLE supabase_admin IN SCHEMA public
  REVOKE TRUNCATE, REFERENCES, TRIGGER ON TABLES FROM anon, authenticated;
```

**Severity:** High-priority hardening. This finding is not a claim that the normal PostgREST interface exposes a direct TRUNCATE operation; it records unnecessary and dangerous database privileges that must be removed before treating the ACL posture as clean.

No production ACL or default-privilege changes were made during this audit.


## Finding F — RLS coverage, views, storage, and location privacy

### Public-schema tables
- All current ordinary/partitioned tables in the `public` schema have RLS enabled (no RLS-disabled public table was returned by the live catalog check).
- The two no-policy tables from Finding A remain server-only by their grants.
- RLS is not forced for table owners; this is normal for Supabase-owned tables, but privileged functions and service-role paths still require review.

### Views
All five current public views have `security_invoker=true`; the three seller-facing views also have `security_barrier=true`:
- `ai_usage_daily_summary`
- `ai_usage_monthly_overview`
- `seller_public_badges`
- `seller_public_reviews`
- `seller_review_summaries`

The AI usage views read underlying tables whose RLS policies restrict rows to Kenza admins. Seller review/badge views read only published/verified data through the underlying RLS rules. No owner-context view bypass was found in this sample.

### Storage buckets and policies
- `member-avatars`: public bucket, 5 MiB maximum, JPEG/PNG/WebP. Authenticated upload/update/delete paths are restricted to the caller's UID folder.
- `store-media`: public bucket, 10 MiB maximum, JPEG/PNG/WebP. Authenticated write/update/delete policies require the caller's UID folder and ownership of the referenced store.
- `product-images`: private bucket, 10 MiB maximum, JPEG/PNG/WebP. Write/update/delete policies require ownership of the product and UID folder; read policy permits the owner or images linked to published products.

**Assessment:** Public visibility of avatar and store-media URLs is an intentional bucket-level behavior and should be treated as public content. Product images remain in a private bucket with a published-product/owner read policy. No storage policy change was made.

### Location privacy
- `product_pickup_points` stores a PostGIS location but its RLS policies allow only the owning product seller to read/write it.
- `seller_public_locations` exposes only governorate, city, and optional area; no latitude/longitude or street address columns exist in this table.
- `seller_pickup_addresses` stores the private courier pickup address and coordinates; its row policies are owner-only. The excessive authenticated TRUNCATE/REFERENCES/TRIGGER grants are separately recorded in Finding E.

**Assessment:** The inspected database structures do not expose exact seller pickup coordinates through these public location tables. Continue checking Flutter UI and API responses to ensure no private pickup fields are accidentally serialized into public product/seller payloads.


### PostgreSQL 17 MAINTAIN privilege — confirmed extension of Finding E

The live database is PostgreSQL 17.11. A follow-up `has_table_privilege(..., 'MAINTAIN')` check confirmed this additional non-row-level privilege:
- `authenticated`: 10 public tables.
- `anon`: `gender_change_requests`, `product_variants`, and `search_synonyms`.

The first remediation plan therefore includes revoking `MAINTAIN` alongside `TRUNCATE`, `REFERENCES`, and `TRIGGER`, both from existing public tables and from the default table ACLs for `postgres` and `supabase_admin`.

The exact proposed SQL and validation plan are recorded in [ACL_HARDENING_REMEDIATION_PLAN.md](ACL_HARDENING_REMEDIATION_PLAN.md). This remains documentation only; no Live ACL/default-privilege changes were applied.
