# Kenza Paymob Migration 1 — MAIN deployment record

**Applied to Supabase MAIN**

## Applied migration

- `supabase/migrations/20261204133128_create_paymob_payments.sql` — Paymob Migration 1 v2.3.
- Applied on 2026-12-04 after the four older pending migrations were applied in chronological order.
- The original v2.2 SQL reference remains historical under `docs/paymob/`.
- The supplied T1-T13 v2.4 SQL pack contains TEST fixture IDs. It was not run on MAIN and must never be run there.

## Preceding MAIN migrations

| MAIN ledger version | Migration |
|---|---|
| `20261204133105` | Restrict backend-only moderation and push tables |
| `20261204133113` | Restrict private delivery route RPCs |
| `20261204133119` | Normalize product variant options |
| `20261204133122` | Secure delivery RPC actor identity |
| `20261204133128` | Create Paymob payments |

## Verification

- GitHub Actions run `47340123688` passed Flutter analyze/tests, Edge Function tests, category/reconstructed-migration/variant checks, and the Paymob migration harness on disposable PostgreSQL 16. It did not connect to Supabase MAIN or TEST.
- MAIN verification confirmed both payment tables and both views exist; RLS is enabled on both raw tables with no client policies; buyer/seller summary view is owned by postgres; authenticated can read the summary view but cannot read raw payment or webhook tables; service_role can update only webhook processing metadata and cannot delete payment history.
- Both payment tables contain zero rows immediately after installation.
- Supabase's advisor reports one critical `security_definer_view` finding for `public.order_payment_summary`. The view is intentionally owner-pinned to `postgres`, uses `security_barrier = true`, filters strictly to buyer/seller via `auth.uid()`, and exposes no Paymob identifiers. The disposable CI harness tests buyer, seller and third-party isolation. This intentional exception still needs a manual security sign-off before checkout is enabled.
- The normalized product variant index and nonblank color/size constraint are installed.
- The delivery RPC actor/session guards are installed; anon/authenticated cannot execute those RPCs directly.

## Remaining before enabling real checkout

- T-S1 still requires a real Paymob Sandbox callback to confirm callback fields/event-id behavior. This was not performed as part of the schema installation.
- No Paymob Edge Function was deployed, no Paymob secrets were configured, and checkout was not activated.
- Do not enable real payment checkout until T-S1 and the remaining payment flow tests are completed.
