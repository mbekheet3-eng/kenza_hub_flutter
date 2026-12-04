# Kenza Paymob Migration 1 — deployment notes

## Files

- `supabase/migrations/20261204150000_create_paymob_payments.sql` — v2.3 main-project candidate. This is the only executable migration in this set.
- Original v2.2 source — preserved verbatim in the separate archive PR #42; historical reference only.
- TEST-only test pack v2.4 was supplied separately; it is not committed in this PR and was not executed.

## What was checked (2026-12-03)

- TEST migration history contains `20261202113716_create_paymob_payments` and `20261202123229_tighten_payment_table_and_view_grants`.
- TEST has the two payment tables and two views. Its `product_orders` table contains the five payment/review columns.
- Read-only privilege inspection confirms `service_role` can SELECT/INSERT webhook events and UPDATE only `processing_outcome` and `processed_at`; it cannot UPDATE the raw payload or DELETE webhook rows. `service_role` cannot DELETE payment rows.
- MAIN currently has no Paymob tables/views or payment columns. Read-only inspection confirms the required `product_orders` base columns (`buyer_id`, `seller_id`, `agreed_price`) are present.
- A read-only audit on 2026-12-04 found 103 migration files in GitHub `main` versus 94 records in the MAIN ledger: 13 repository versions were absent from the ledger, and 4 ledger versions had no matching repository file. The latest MAIN ledger version was `20261204113650`; the latest existing repository migration version was `20261203050000`. Several pending files are explicitly TEST-only and must not be pushed to MAIN. The current audit also found a version collision: the original candidate filename `20261203050000_create_paymob_payments.sql` reused the version already assigned to `20261203050000_normalize_product_variant_options.sql`; this candidate has been renumbered to `20261204150000`.

## Deployment gate

**Do not apply Migration 1 to main yet.** First reconcile the migration-history drift (12 unapplied repository migrations plus two database-only versions) before applying any new migration. Review the schema effects and migration ledger in order. Then verify the resulting `product_orders` schema and permissions, run this candidate on TEST through the approved migration workflow, execute the automated test pack on TEST, and complete the manual Paymob Sandbox callback test (T-S1). Only after all of those pass should a separate explicit approval be requested to apply Migration 1 to the main database.

No SQL migration or test in this package was executed as part of this review.
