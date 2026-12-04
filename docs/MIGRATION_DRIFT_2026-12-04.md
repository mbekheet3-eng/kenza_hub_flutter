# MAIN migration reconciliation — 2026-12-04

## Scope and safety

This document preserves the baseline read-only audit and source-control reconciliation. After that snapshot, four pending MAIN migrations and Paymob Migration 1 were applied to Supabase MAIN on 2026-12-04 in the recorded order below. No TEST project was accessed and no Paymob Edge Function was deployed.

The live migration ledger remains authoritative for what is deployed. Reconstructed source files below are explicitly labeled as reconstructed; they are not claimed to be byte-for-byte copies of the original SQL.

## Baseline audit before this cleanup branch

- GitHub `main`: 103 SQL migration files.
- Supabase MAIN migration ledger: 94 records.
- Repository versions not represented in the MAIN ledger: 13.
- MAIN ledger versions without a matching source file in GitHub `main`: 4.
- Latest MAIN ledger version: `20261204113650`.
- Latest pre-cleanup repository migration version: `20261203050000`.

### The 13 repository versions not in the MAIN ledger

1. `20261129110000_add_product_details_fields` — explicitly labeled TEST-only and uses a different version from the MAIN ledger's `20261130001622_add_product_details_fields`.
2. `20261130170000_add_bundle_orders` — explicitly approved for TEST only.
3. `20261130204643_fix_bundle_reservation_release_guard` — bundle follow-up.
4. `20261130205521_fix_overlapping_bundle_stock_restore` — bundle follow-up.
5. `20261130205623_enable_pg_cron_for_bundle_orders` — bundle cron extension setup.
6. `20261130205640_schedule_bundle_order_lifecycle_every_15_minutes` — bundle cron schedule.
7. `20261130210252_test_safe_push_dispatch` — TEST-only and hardcodes the TEST Edge Function URL.
8. `20261130210627_guard_bundle_reserved_variant_quantity` — bundle follow-up.
9. `20261201014641_secure_delivery_order_actor_identity_and_rpc_grants` — old draft depends on a bundle RPC absent from MAIN and contains a broad SECURITY DEFINER grant loop.
10. `20261201014759_restrict_backend_only_moderation_and_push_tables` — live privileges already match its intended restriction.
11. `20261201021000_allow_verified_service_role_delivery_rpcs` — old draft depends on the bundle RPC and uses deprecated `auth.role()`.
12. `20261203040000_restrict_private_delivery_route_rpcs` — live function grants already match its intended restriction.
13. `20261203050000_normalize_product_variant_options` — still pending; live MAIN currently has no normalized duplicate groups and no blank option rows.

### Four versions recorded in MAIN but missing matching source files

- `20261130001622_add_product_details_fields`
- `20261130001627_restrict_message_updates_to_read_at`
- `20261204113634_add_category_expansion_leaves_20261204`
- `20261204113650_ensure_category_other_options_sort_last_20261204`

## Read-only facts verified on MAIN

- `public.products` contains nullable `size`, `brand`, `material`, and `defects` columns.
- `public.messages`: authenticated has UPDATE only on `read_at`; no table-level UPDATE and no UPDATE on `body` or `sender_id`.
- `product_moderation` and `push_notification_deliveries`: anon/authenticated have no table privileges; service_role retains access.
- `get_delivery_route_input(uuid)` and `get_service_area_route_input(uuid)`: anon/authenticated cannot execute; service_role can execute.
- `product_variants`: one row; no normalized duplicate groups were found.
- Bundle-order tables/RPCs are absent from MAIN. The app feature flag defaults bundle orders off.
- `pg_cron` is installed, but bundle migrations/scheduling are not approved for MAIN.
- At the baseline audit, MAIN had no Paymob payment tables/views or payment-related columns. Migration 1 has since created them; the required `product_orders` base fields (buyer_id, seller_id, agreed_price) were present.
- The two delivery RPCs `create_delivery_product_order` and `accept_product_offer_with_delivery` are SECURITY DEFINER and currently executable only by service_role. Their Edge Functions validate the end-user JWT before invoking them. The SQL function bodies themselves do not independently compare the supplied actor/buyer ID with `auth.uid()`; the new targeted migration adds that defense-in-depth while preserving the service_role backend path.

## Source-control cleanup prepared on this branch

- Moved the eight TEST-only/unapproved migration files out of `supabase/migrations` and into `supabase/test-only/migrations`. Supabase CLI does not apply files from that folder.
- Added `supabase/test-only/README.md` documenting the TEST-only boundary.
- Archived the two old delivery RPC migration drafts outside the executable migration folder. They are not safe for MAIN as written.
- Added reconstructed source files matching the four already-recorded MAIN migration versions. Their headers explicitly state that the original applied SQL was not retained.
- Added `20261204120000_secure_delivery_rpc_actor_identity.sql`, a narrower MAIN-compatible hardening migration for the two existing delivery RPCs. It does not reference the absent bundle RPC and does not grant authenticated direct execution.
- Added a disposable-PostgreSQL test script for the new identity guard and included it in Flutter analyze workflow's migration test job.

### Actual migration state after production application

The four pending migration sources and Paymob Migration 1 were applied to Supabase MAIN in this order. Supabase generated the actual ledger versions below; the repository source filenames and test-script paths are reconciled to these versions in the follow-up source-control PR.

1. `20261204133105_restrict_backend_only_moderation_and_push_tables`
2. `20261204133113_restrict_private_delivery_route_rpcs`
3. `20261204133119_normalize_product_variant_options`
4. `20261204133122_secure_delivery_rpc_actor_identity`
5. `20261204133128_create_paymob_payments`

The four earlier migrations aligned existing grants, tightened route RPC access, normalized product-variant uniqueness/nonblank options, and added delivery RPC actor/session checks. Paymob Migration 1 created the payment and webhook tables, payment columns, constraints, triggers, indexes and views.

## Deployment boundary

The five migrations above are now recorded in the MAIN ledger and their source files are being aligned to the generated versions. Do not replay them manually or run `supabase db push` until the repository and live migration ledger are confirmed aligned. Paymob schema installation does not activate checkout: T-S1 (a real Paymob Sandbox callback) remains outstanding, and no Paymob Edge Function or secrets have been deployed.
