# Kenza Flutter ↔ Supabase Data Contract (initial audit)

> Audited from branch `phase-1/prelaunch-critical-fixes` on 2026-11-29. This is a focused first-pass map, not a complete screen-by-screen certification. Live database remains authoritative for actual column constraints and RLS.

## Confirmed screen/service contracts

| Flutter area | Supabase object(s) | Observed operation / fields | Notes for UI work |
|---|---|---|---|
| Marketplace listing feed | `products`, `categories`, `product_images`, `product_variants` | Read published products; product select includes id, owner_id, category_id, title, description, custom_category_name, price, currency, audience, condition, location, quantity, service_area_id, status, has_variants, created_at and nested images/variants | Keep field names exact. Do not assume category_id is non-null: live DB permits null. |
| Category browsing | `categories` | Reads id,parent_id,name_ar,name_en,name_fr,slug,sort_order where is_active=true | Keep all three translations and hierarchy fields. |
| Search | RPC `search_products`; then product lookup | Sends search_query, p_category_id, p_min_price, p_max_price, p_sort, p_limit, p_offset; expects items,total_count,has_more | RPC response contract must be preserved if redesigning search UI. |
| Product form | `products`, `product_images`, `product_variants`, `profiles`, `account_roles`, `service_areas`; product pickup-point RPCs | Reads own gender and active Pro Seller role; loads active service areas; variant sync inserts/updates/deletes rows; product pickup point uses get/set/clear RPCs | Seller's product service area and product pickup point are not the buyer's delivery address/coverage check. Keep separate. |
| Product model | `products` + nested image/variant records | `Product.categoryId` is now `String?`; `fromMap` reads `category_id` as nullable. Other fields map status/audience/condition/location/quantity/service_area_id/has_variants and nested variants | Model now matches the live nullable `products.category_id` contract. Flutter analyze/tests/build have not yet verified this change. |
| Profile | `profiles`, `member_public_profiles`, marketplace service, account access service, stores/roles | Reads display_name/avatar_url; writes profile display_name/avatar_url; loads own products and account access | Public first-name/avatar data is in separate `member_public_profiles`; do not expose private profile fields. |
| Seller pickup address | `seller_pickup_addresses` | Owner-scoped upsert with address, landmark, contact_phone, pickup_instructions, latitude, longitude, updated_at | Private data. Do not query this table for public seller cards or expose it in product detail. |
| Seller public profile | `seller_public_locations` plus public views `seller_review_summaries`, `seller_public_reviews`, `seller_public_badges` | Reads coarse governorate/city/area, public review summary/list, badge data | Views are not included in the base table inventory; document their definitions and security_invoker/RLS behavior separately. |

## Delivery and order constraints (database-side)

- Buyer address and road-distance verification are represented by delivery snapshot fields on offers/orders; they are not equivalent to the seller's product service area.
- Order creation requires a verified delivery snapshot; do not implement direct client-side insert into `product_orders`.
- Delivery offer acceptance uses the dedicated authenticated server flow; do not restore/call a revoked legacy RPC.
- Seller pickup address is a separate private record and is not currently evidence of a courier API integration.

## Screen redesign guardrails

1. UI-only changes may rearrange widgets, typography, spacing, colors, and local presentation without changing database contracts.
2. If a screen changes a field, filter, sort, or write operation, confirm the exact live column/RPC/policy first.
3. Never make nullable live fields mandatory in a model/form without a deliberate migration and backfill plan.
4. Never infer that a table can be read/written just because it exists; RLS and grants also govern access.
5. Any new query must be tested against a real authenticated/anonymous role as appropriate.
6. Update this file whenever a screen's data contract changes.

## Incomplete audit items

- Inspect remaining screens and services (offers, messaging, notifications, favorites, stores, admin, verification, AI usage) and map every query/write.
- Capture all public views and their definitions/security settings.
- Map RPC signatures and grants to their Flutter call sites; audit direct writes against RLS policies.
- Compare every applied migration SQL body with the exact original committed source. Current migration count/name parity is not proof of SQL parity.
- Run `flutter analyze`, tests, and an APK build after code changes. The nullable-category model change was committed on this branch; runtime/build verification remains pending.
