# Kenza — Live Database Blueprint

> **Snapshot:** 2026-11-29 (Supabase project `mxdcfewkajwvtwtjoeia`)  
> **Scope:** read-only inventory of the live `public` schema. This document is a baseline, not a migration certification and not a substitute for reviewing policies/function bodies.

## Status and safe-use rules

- Live inventory reports **32 public tables**; all 32 report RLS enabled.
- Supabase migration history reports **90 applied migrations** (latest: `20261129090624 revoke_public_access_to_seller_pickup_addresses`).
- Migration filename/count reconciliation previously reached a numerical match, but several files were reconstructed/renamed. **SQL source equivalence has not been proven.** Do not run `supabase db push`, replay migrations, rename applied migrations, or edit old migration files until a content-level audit is complete.
- No database changes were made while preparing this snapshot.
- Before changing a Flutter screen, confirm its query/write contract against the live columns and RLS policy. Never add a guessed column or write around a denied policy.
- Never place Supabase `service_role` or secret keys in Flutter. Privileged operations belong in authenticated Edge Functions/RPCs with server-side authorization.

## Domain map

### Identity & access

`profiles` · `member_public_profiles` · `gender_change_requests` · `admin_accounts` · `account_roles`

### Catalog & listings

`categories` · `products` · `product_images` · `product_variants` · `product_pickup_points` · `product_moderation` · `search_synonyms`

### Marketplace transactions

`product_offers` · `product_orders` · `seller_reviews` · `favorites`

### Messaging & notifications

`conversations` · `messages` · `notifications` · `device_tokens` · `push_notification_deliveries`

### Seller & stores

`seller_public_locations` · `seller_verifications` · `seller_phone_badge_status` · `pro_seller_requests` · `stores` · `seller_pickup_addresses`

### Delivery coverage

`service_areas`

### AI governance & usage

`ai_usage_limits` · `ai_model_pricing` · `ai_usage_settings` · `ai_usage_events`

## Live table inventory

### `profiles`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `display_name` (text, nullable); `avatar_url` (text, nullable); `created_at` (timestamptz); `gender` (text, nullable).
- Foreign keys: `id` → `profiles.id`; `id` → `auth.users.id`.

### `categories`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `parent_id` (uuid, nullable); `name_ar` (text); `name_en` (text); `slug` (text); `sort_order` (int4); `is_active` (bool); `created_at` (timestamptz); `name_fr` (text); `search_name_ar_normalized` (text, nullable, generated); `search_name_en_normalized` (text, nullable, generated); `search_name_fr_normalized` (text, nullable, generated).
- Foreign keys: `category_id` → `categories.id`; `category_id` → `categories.id`; `parent_id` → `categories.id`.

### `products`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `owner_id` (uuid); `category_id` (uuid, nullable); `title` (text); `description` (text, nullable); `price` (numeric); `currency` (text); `status` (text); `created_at` (timestamptz); `audience` (text); `custom_category_name` (text, nullable); `search_title_normalized` (text, nullable, generated); `search_description_normalized` (text, nullable, generated); `search_custom_category_normalized` (text, nullable, generated); `has_variants` (bool); `reserved_by_order_id` (uuid, nullable); `condition` (text, nullable); `location` (text, nullable); `quantity` (int4); `service_area_id` (uuid, nullable).
- Foreign keys: `service_area_id` → `service_areas.id`; `owner_id` → `auth.users.id`; `category_id` → `categories.id`; `product_id` → `products.id`; `product_id` → `products.id`; `product_id` → `products.id`; `product_id` → `products.id`; `product_id` → `products.id`; `product_id` → `products.id`; `product_id` → `products.id`; `product_id` → `products.id`.

### `product_images`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `product_id` (uuid); `storage_path` (text); `alt_text` (text, nullable); `sort_order` (int4); `created_at` (timestamptz).
- Foreign keys: `product_id` → `products.id`.

### `product_orders`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `product_id` (uuid); `buyer_id` (uuid); `seller_id` (uuid); `agreed_price` (numeric); `currency` (text); `status` (text); `buyer_note` (text, nullable); `created_at` (timestamptz); `updated_at` (timestamptz); `expires_at` (timestamptz, nullable); `reminder_sent_at` (timestamptz, nullable); `variant_id` (uuid, nullable); `quantity` (int4); `variant_color` (text, nullable); `variant_size` (text, nullable); `hold_expires_at` (timestamptz, nullable); `postponement_requested_at` (timestamptz, nullable); `postponement_requested_until` (timestamptz, nullable); `postponement_extension_count` (int4); `stock_restored_at` (timestamptz, nullable); `cancellation_reason` (text, nullable); `cancellation_note` (text, nullable); `source_offer_id` (uuid, nullable); `delivery_service_area_id` (uuid, nullable); `delivery_address` (text, nullable); `delivery_landmark` (text, nullable); `delivery_latitude` (float8, nullable); `delivery_longitude` (float8, nullable); `delivery_road_distance_km` (numeric, nullable).
- Foreign keys: `buyer_id` → `auth.users.id`; `seller_id` → `auth.users.id`; `delivery_service_area_id` → `service_areas.id`; `source_offer_id` → `product_offers.id`; `variant_id, product_id` → `product_variants.id, product_id`; `product_id` → `products.id`; `order_id` → `product_orders.id`.

### `product_offers`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `product_id` (uuid); `buyer_id` (uuid); `seller_id` (uuid); `offered_price` (numeric); `currency` (text); `status` (text); `message` (text, nullable); `created_at` (timestamptz); `updated_at` (timestamptz); `counter_price` (numeric, nullable); `counter_message` (text, nullable); `countered_at` (timestamptz, nullable); `delivery_service_area_id` (uuid, nullable); `delivery_address` (text, nullable); `delivery_landmark` (text, nullable); `delivery_latitude` (float8, nullable); `delivery_longitude` (float8, nullable); `delivery_road_distance_km` (numeric, nullable).
- Foreign keys: `delivery_service_area_id` → `service_areas.id`; `buyer_id` → `auth.users.id`; `product_id` → `products.id`; `source_offer_id` → `product_offers.id`; `seller_id` → `auth.users.id`.

### `conversations`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `product_id` (uuid); `buyer_id` (uuid); `seller_id` (uuid); `created_at` (timestamptz); `last_message_at` (timestamptz).
- Foreign keys: `conversation_id` → `conversations.id`; `buyer_id` → `auth.users.id`; `product_id` → `products.id`; `seller_id` → `auth.users.id`.

### `messages`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `conversation_id` (uuid); `sender_id` (uuid); `body` (text); `created_at` (timestamptz); `read_at` (timestamptz, nullable).
- Foreign keys: `sender_id` → `auth.users.id`; `conversation_id` → `conversations.id`.

### `favorites`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `user_id` (uuid); `product_id` (uuid); `created_at` (timestamptz).
- Foreign keys: `user_id` → `auth.users.id`; `product_id` → `products.id`.

### `notifications`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `user_id` (uuid); `type` (text); `title` (text); `body` (text); `data` (jsonb); `event_key` (text); `is_read` (bool); `read_at` (timestamptz, nullable); `created_at` (timestamptz).
- Foreign keys: `notification_id` → `notifications.id`; `user_id` → `auth.users.id`.

### `device_tokens`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `user_id` (uuid); `token` (text); `platform` (text); `is_active` (bool); `created_at` (timestamptz); `updated_at` (timestamptz); `last_seen_at` (timestamptz).
- Foreign keys: `device_token_id` → `device_tokens.id`; `user_id` → `auth.users.id`.

### `member_public_profiles`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `first_name` (text); `avatar_url` (text, nullable); `updated_at` (timestamptz).
- Foreign keys: `id` → `profiles.id`.

### `gender_change_requests`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `member_id` (uuid); `current_gender` (text); `requested_gender` (text); `reason` (text, nullable); `status` (text); `reviewed_by` (uuid, nullable); `reviewed_at` (timestamptz, nullable); `admin_note` (text, nullable); `created_at` (timestamptz).
- Foreign keys: `reviewed_by` → `auth.users.id`; `member_id` → `auth.users.id`.

### `product_moderation`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `product_id` (uuid, nullable); `owner_id` (uuid); `status` (text); `result` (jsonb, nullable); `reviewed_at` (timestamptz, nullable); `created_at` (timestamptz); `updated_at` (timestamptz).
- Foreign keys: `owner_id` → `auth.users.id`; `product_id` → `products.id`.

### `search_synonyms`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `canonical_term` (text); `alias_term` (text); `language_code` (text); `category_id` (uuid, nullable); `is_active` (bool); `created_at` (timestamptz); `normalized_canonical` (text, nullable, generated); `normalized_alias` (text, nullable, generated).
- Foreign keys: `category_id` → `categories.id`.

### `seller_reviews`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `order_id` (uuid); `buyer_id` (uuid); `seller_id` (uuid); `rating` (int2); `comment` (text, nullable); `status` (text); `created_at` (timestamptz).
- Foreign keys: `order_id` → `product_orders.id`; `buyer_id` → `auth.users.id`; `seller_id` → `auth.users.id`.

### `seller_public_locations`
- RLS: **enabled**; primary key: `seller_id`.
- Columns: `seller_id` (uuid); `governorate` (text); `city` (text); `area` (text, nullable); `created_at` (timestamptz); `updated_at` (timestamptz).
- Foreign keys: `seller_id` → `auth.users.id`.

### `seller_verifications`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `seller_id` (uuid); `verification_type` (text); `status` (text); `submitted_at` (timestamptz); `reviewed_at` (timestamptz, nullable); `reviewed_by` (uuid, nullable); `updated_at` (timestamptz).
- Foreign keys: `reviewed_by` → `auth.users.id`; `seller_id` → `auth.users.id`.

### `seller_phone_badge_status`
- RLS: **enabled**; primary key: `seller_id`.
- Columns: `seller_id` (uuid); `verified_at` (timestamptz).
- Foreign keys: `seller_id` → `auth.users.id`.

### `admin_accounts`
- RLS: **enabled**; primary key: `user_id`.
- Columns: `user_id` (uuid); `is_active` (bool); `is_super_admin` (bool); `granted_by` (uuid, nullable); `granted_at` (timestamptz).
- Foreign keys: `user_id` → `auth.users.id`; `granted_by` → `auth.users.id`.

### `account_roles`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `user_id` (uuid); `role` (text); `is_active` (bool); `granted_by` (uuid, nullable); `granted_at` (timestamptz).
- Foreign keys: `user_id` → `auth.users.id`; `granted_by` → `auth.users.id`.

### `pro_seller_requests`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `user_id` (uuid); `requested_store_name` (text); `store_type` (text); `store_description` (text, nullable); `status` (text); `admin_note` (text, nullable); `reviewed_by` (uuid, nullable); `reviewed_at` (timestamptz, nullable); `created_at` (timestamptz); `updated_at` (timestamptz).
- Foreign keys: `user_id` → `auth.users.id`; `reviewed_by` → `auth.users.id`.

### `stores`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `owner_id` (uuid); `store_name` (text); `store_type` (text); `description` (text, nullable); `logo_url` (text, nullable); `banner_url` (text, nullable); `status` (text); `created_at` (timestamptz); `updated_at` (timestamptz).
- Foreign keys: `owner_id` → `auth.users.id`.

### `product_variants`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `product_id` (uuid); `color` (text, nullable); `size` (text, nullable); `quantity` (int4); `created_at` (timestamptz).
- Foreign keys: `product_id` → `products.id`; `variant_id, product_id` → `product_variants.id, product_id`.

### `push_notification_deliveries`
- RLS: **enabled**; primary key: `notification_id`, `device_token_id`.
- Columns: `notification_id` (uuid); `device_token_id` (uuid); `status` (text); `attempts` (int4); `claimed_at` (timestamptz); `sent_at` (timestamptz, nullable); `last_error` (text, nullable).
- Foreign keys: `notification_id` → `notifications.id`; `device_token_id` → `device_tokens.id`.

### `ai_usage_limits`
- RLS: **enabled**; primary key: `service_key`.
- Columns: `service_key` (text); `individual_daily_limit` (int4); `pro_seller_daily_limit` (int4); `requests_per_minute` (int4); `updated_at` (timestamptz); `updated_by` (uuid, nullable).
- Foreign keys: `updated_by` → `auth.users.id`.

### `ai_model_pricing`
- RLS: **enabled**; primary key: `model`.
- Columns: `model` (text); `input_cost_per_million_usd` (numeric, nullable); `output_cost_per_million_usd` (numeric, nullable); `updated_at` (timestamptz); `updated_by` (uuid, nullable); `scheduled_input_cost_per_million_usd` (numeric, nullable); `scheduled_output_cost_per_million_usd` (numeric, nullable); `scheduled_effective_at` (timestamptz, nullable).
- Foreign keys: `updated_by` → `auth.users.id`.

### `ai_usage_settings`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (int2); `monthly_budget_usd` (numeric, nullable); `updated_at` (timestamptz); `updated_by` (uuid, nullable).
- Foreign keys: `updated_by` → `auth.users.id`.

### `ai_usage_events`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (int8); `user_id` (uuid); `service_key` (text); `request_id` (uuid); `attempt_no` (int2); `model` (text); `tier` (text); `consumed_at` (timestamptz); `finished_at` (timestamptz, nullable); `provider_http_status` (int4, nullable); `succeeded` (bool, nullable); `input_tokens` (int8, nullable); `output_tokens` (int8, nullable); `estimated_cost_usd` (numeric, nullable).
- Foreign keys: `user_id` → `auth.users.id`.

### `service_areas`
- RLS: **enabled**; primary key: `id`.
- Columns: `id` (uuid); `name_ar` (text); `name_en` (text, nullable); `name_fr` (text, nullable); `governorate` (text); `city` (text); `boundary` (geometry, nullable); `is_active` (bool); `created_at` (timestamptz); `updated_at` (timestamptz); `max_road_distance_km` (numeric, nullable); `center` (geometry, nullable).
- Foreign keys: `delivery_service_area_id` → `service_areas.id`; `delivery_service_area_id` → `service_areas.id`; `service_area_id` → `service_areas.id`.

### `product_pickup_points`
- RLS: **enabled**; primary key: `product_id`.
- Columns: `product_id` (uuid); `location` (geometry); `updated_at` (timestamptz).
- Foreign keys: `product_id` → `products.id`.

### `seller_pickup_addresses`
- RLS: **enabled**; primary key: `user_id`.
- Columns: `user_id` (uuid); `address` (text); `landmark` (text, nullable); `contact_phone` (text); `pickup_instructions` (text, nullable); `latitude` (float8); `longitude` (float8); `created_at` (timestamptz); `updated_at` (timestamptz).
- Foreign keys: `user_id` → `auth.users.id`.

## Live Edge Functions

| Function | Status | Version | JWT required |
|---|---:|---:|---:|
| `suggest-product-details` | ACTIVE | 11 | Yes |
| `check-delivery-distance` | ACTIVE | 2 | Yes |
| `create-delivery-order` | ACTIVE | 1 | Yes |
| `send-push-notification` | ACTIVE | 12 | No |
| `gemini-connectivity-check` | ACTIVE | 9 | Yes |
| `accept-delivery-offer` | ACTIVE | 1 | Yes |
| `visual-product-search` | ACTIVE | 17 | Yes |
| `review-product-images` | ACTIVE | 18 | Yes |
| `translate-product-description` | ACTIVE | 5 | Yes |

## Key data flows (conceptual map)

- **Listing:** `auth.users` → `profiles` / `member_public_profiles`; seller creates `products`, with `categories`, `product_images`, optional `product_variants`, and moderation in `product_moderation`.
- **Discovery:** `categories`, `products`, `product_images`, `search_synonyms`; audience restrictions are enforced by product policies, not UI filtering alone.
- **Offer to order:** `product_offers` → accepted offer RPC/Edge Function → `product_orders`; orders may reference `product_variants` and carry a delivery snapshot.
- **Chat:** `conversations` → `messages`; conversations are associated with a product and buyer/seller.
- **Delivery:** `service_areas` provide pilot coverage; buyer delivery details are snapshotted on `product_offers` / `product_orders`; seller pickup details are private in `seller_pickup_addresses`.
- **Trust:** `seller_reviews`, `seller_verifications`, `seller_phone_badge_status`, `product_moderation`.
- **Notifications:** `notifications` → `push_notification_deliveries` → `device_tokens`.
- **AI controls:** `ai_usage_limits`, `ai_model_pricing`, `ai_usage_settings`, `ai_usage_events`.

## Important write-path constraints

- Orders have a verified-delivery snapshot guard. Do not insert directly from Flutter; use the approved server-side flow.
- Offer acceptance for delivery uses the verified delivery acceptance flow; do not call the revoked legacy acceptance path.
- Seller pickup addresses are private and owner-scoped; never expose them on public seller/product screens.
- Product publication is guarded by image moderation and product state rules.
- Product audience values in the live schema: `all`, `men_only`, `women_only`.

## Known review items from current Supabase advisors

- Security advisor reports several `SECURITY DEFINER` RPCs callable by `authenticated`; each must be reviewed individually for intended exposure and authorization. This inventory alone does not prove exploitability.
- Leaked-password protection is reported disabled.
- Performance advisor reports 8 foreign keys without covering indexes and multiple permissive RLS policies on selected tables. Review before changing indexes/policies; do not blindly apply advisor suggestions.

## Related audit documents

- [Flutter ↔ Supabase data contract](./FLUTTER_DATA_CONTRACT.md)
- [Security and performance advisor review](./SECURITY_ADVISOR_REVIEW.md)

## What remains before calling this the developer handoff baseline

1. Content-level comparison of every applied migration against its original GitHub source and the live schema; current numerical filename alignment is insufficient.
2. Export and document every RLS policy, function signature/body, trigger, view, storage bucket/policy, and relevant grants.
3. Map each Flutter screen/repository/service to exact tables, columns, RPCs, and Edge Functions; list read/write contracts and missing/unused fields.
4. Run Flutter static analysis/tests after any code changes; no app code was changed in this snapshot.

## Change protocol for developers

1. Inspect this document and the live schema before editing a screen.
2. Keep UI-only changes separate from data-contract changes.
3. For schema changes, create a new migration; never rewrite an already-applied migration.
4. Review RLS, grants, triggers, RPC and Edge Function behavior with the change.
5. Do not apply to Live or merge to `main` without explicit owner approval.
6. Update this blueprint and Flutter data-contract map in the same reviewed change.
