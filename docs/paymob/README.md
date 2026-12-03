# Kenza Paymob Migration 1 — deployment notes

## Files

- `supabase/migrations/20261203050000_create_paymob_payments.sql` — v2.3 main-project candidate. This is the only executable migration in this set.
- Original v2.2 source — preserved verbatim in the separate archive PR #42; historical reference only.
- Test pack v2.5 — accompanying TEST-only test-plan artifact supplied with this review; it is not committed in this PR and was not executed.

## What was checked (2026-12-03)

- TEST migration history contains `20261202113716_create_paymob_payments` and `20261202123229_tighten_payment_table_and_view_grants`.
- TEST has the two payment tables and two views. Its `product_orders` table contains the five payment/review columns.
- Read-only privilege inspection confirms `service_role` can SELECT/INSERT webhook events and UPDATE only `processing_outcome` and `processed_at`; it cannot UPDATE the raw payload or DELETE webhook rows. `service_role` cannot DELETE payment rows.
- Main project has no Paymob tables/views or payment columns yet. The existing `product_orders` base columns required by Migration 1 are present.
- Main project migration history has diverged from GitHub `main`: 12 repository migration files are unapplied in the main database, and two database-only history versions (`20261130001622` and `20261130001627`) are absent from the repository (latest DB version `20261130001627`; latest repo migration `20261203040000`).

## Deployment gate

**Do not apply Migration 1 to main yet.** First reconcile the migration-history drift (12 unapplied repository migrations plus two database-only versions) before applying any new migration. Review the schema effects and migration ledger in order. Then verify the resulting `product_orders` schema and permissions, run this candidate on TEST through the approved migration workflow, execute the automated test pack on TEST, and complete the manual Paymob Sandbox callback test (T-S1). Only after all of those pass should a separate explicit approval be requested to apply Migration 1 to the main database.

No SQL migration or test in this package was executed as part of this review.
