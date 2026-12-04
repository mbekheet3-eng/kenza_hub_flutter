# Kenza Paymob Migration 1 — deployment notes

> Review branch rebased on current MAIN; deployment remains explicitly gated.

## Files

- `supabase/migrations/20261204150000_create_paymob_payments.sql` — v2.3 main-project candidate. This is the only executable migration in this set.
- Original v2.2 source — preserved verbatim in the separate archive PR #42; historical reference only.
- TEST-only test pack v2.4 was supplied separately; it is not committed in this PR and was not executed.

## What was checked (2026-12-04)

- MAIN has no Paymob payment tables/views or payment-related columns yet.
- The required base `product_orders` fields (`buyer_id`, `seller_id`, `agreed_price`) exist.
- Read-only MAIN privilege inspection confirmed `service_role` can SELECT/INSERT webhook events and UPDATE only `processing_outcome` and `processed_at`; it cannot update raw payload or delete webhook rows. It cannot delete payment rows.
- The disposable-PostgreSQL harness `scripts/test_paymob_migration.sh` uses synthetic fixture IDs and does not connect to Supabase MAIN or TEST. A prior run exposed a malformed test-block delimiter; that test harness correction is included here and requires a fresh successful CI run before this candidate can be considered review-ready.
- The user-supplied T1-T13 v2.4 SQL pack contains TEST fixture IDs and was not executed. It must never be run on MAIN. The disposable harness covers the core database assertions but is not a substitute for the live Paymob callback test.
- PR #55 and follow-up PR #58 have reconciled the repository migration sources: four versions already recorded in MAIN have reconstructed source files; eight TEST-only/unapproved files are under `supabase/test-only/migrations`; two obsolete drafts are archived; disposable regression tests cover the reconstructed sources and variant normalization. The current drift report is `docs/MIGRATION_DRIFT_2026-12-04.md`.
- After PR #55, four existing migration versions remain pending against the MAIN ledger. If this Paymob candidate is later merged, it will be an additional pending migration (five total); none has been applied by this PR.
- The candidate has a unique version `20261204150000`, after the current MAIN ledger's latest version `20261204113650`. The previous `20261203050000` candidate filename collided with the existing product-variant migration and was replaced.

## Deployment gate

**Keep this PR as a draft; do not merge or apply Migration 1 to MAIN yet.**

- The disposable-PostgreSQL validation passed, but the original T-S1 check still requires a real Paymob Sandbox callback. That callback has not been run.
- No Supabase TEST database was accessed, and no migration was applied to Supabase MAIN.
- Do not run `supabase db push`: the four pre-existing pending MAIN migrations must be reviewed and explicitly approved in order, and this Paymob candidate would be the fifth pending migration after it is merged.
- Any Paymob Sandbox callback against the MAIN Supabase project would create test payment records in production data; it requires separate explicit approval and a controlled cleanup plan.
- Do not merge or apply this candidate to MAIN until the Paymob callback test, migration-order review, and separate explicit production approval are complete.

