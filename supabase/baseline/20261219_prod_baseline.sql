-- Kenza Hub baseline DDL (PROD)
-- مولّد آليًا من هيكل قاعدة PROD (mxdcfewkajwvtwtjoeia) بتاريخ 2026-12-19، قراءة فقط، هيكل بس من غير بيانات مستخدمين.
-- الحالة: لسه ما اتسجلش في المستودع ولا اتجرب على قاعدة فاضية.
-- النطاق: schema public فقط (جداول/دوال/سياسات/صلاحيات/triggers/views/فهارس/قيود).
-- بره النطاق: storage buckets وسياساتها، auth config وtriggers على auth.users،
-- cron jobs، realtime publication، البيانات المرجعية، أسرار/مفاتيح، Edge Functions.
-- ملحوظة: ترتيب الإنشاء extensions ثم sequences ثم دالة normalize_search_text
-- (لأن أعمدة generated بتعتمد عليها) ثم الجداول ثم باقي الدوال مع
-- check_function_bodies=off ثم القيود والفهارس والـviews والـtriggers وRLS والصلاحيات.


-- ============================================================
-- Extensions (الموجودة في PROD)
-- ============================================================

-- pg_cron 1.6.4 في pg_catalog: تفعيلها من إعدادات Supabase، مش من migration عادية
create extension if not exists "pg_net" with schema "extensions"; -- PROD version 0.20.4
-- pg_stat_statements 1.11 في extensions: تفعيلها من إعدادات Supabase، مش من migration عادية
create extension if not exists "pg_trgm" with schema "extensions"; -- PROD version 1.6
create extension if not exists "pgcrypto" with schema "extensions"; -- PROD version 1.3
-- plpgsql 1.0 في pg_catalog: افتراضية، مش محتاجة إنشاء
create extension if not exists "postgis" with schema "extensions"; -- PROD version 3.3.7
-- supabase_vault 0.3.1 في vault: تفعيلها من إعدادات Supabase، مش من migration عادية
create extension if not exists "uuid-ossp" with schema "extensions"; -- PROD version 1.1

-- ============================================================
-- Sequences
-- ============================================================

create sequence if not exists public."ai_usage_events_id_seq" as bigint start with 1 increment by 1 minvalue 1 maxvalue 9223372036854776000 cache 1 no cycle;
create sequence if not exists public."auction_audit_log_id_seq" as bigint start with 1 increment by 1 minvalue 1 maxvalue 9223372036854776000 cache 1 no cycle;

-- ============================================================
-- دالة normalize_search_text أولًا (أعمدة generated بتعتمد عليها)
-- ============================================================

CREATE OR REPLACE FUNCTION public.normalize_search_text(p_text text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE PARALLEL SAFE
 SET search_path TO ''
AS $function$
 select pg_catalog.btrim(pg_catalog.regexp_replace(
  pg_catalog.regexp_replace(
   pg_catalog.translate(
    pg_catalog.translate(pg_catalog.lower(coalesce(p_text,'')), 'أإآٱىةـ', 'اااايه'),
    'àáâäãåāăąèéêëēėęěìíîïīòóôöõøōùúûüūýÿçćčñńňśšşžźż',
    'aaaaaaaaaeeeeeeeeiiiiiooooooouuuuuyycccnnnssszzz'
   ),
   U&'[\064B-\065F\0670]', '', 'g'
  ),
  '[[:space:]]+', ' ', 'g'
 ));
$function$;

-- ============================================================
-- Tables
-- ============================================================

create table if not exists public."account_deletion_requests" (
  "id" uuid default gen_random_uuid() not null,
  "user_id" uuid not null,
  "requested_at" timestamp with time zone default now() not null,
  "status" text default 'pending'::text not null,
  "processed_at" timestamp with time zone,
  "processing_note" text,
  "created_at" timestamp with time zone default now() not null
);
create table if not exists public."account_roles" (
  "id" uuid default gen_random_uuid() not null,
  "user_id" uuid not null,
  "role" text not null,
  "is_active" boolean default true not null,
  "granted_by" uuid,
  "granted_at" timestamp with time zone default now() not null
);
create table if not exists public."admin_accounts" (
  "user_id" uuid not null,
  "is_active" boolean default true not null,
  "is_super_admin" boolean default false not null,
  "granted_by" uuid,
  "granted_at" timestamp with time zone default now() not null
);
create table if not exists public."admin_actions" (
  "id" uuid default gen_random_uuid() not null,
  "admin_id" uuid not null,
  "action" text not null,
  "target_type" text not null,
  "target_id" text,
  "reason" text,
  "created_at" timestamp with time zone default now() not null
);
create table if not exists public."admin_user_data_access_log" (
  "id" uuid default gen_random_uuid() not null,
  "admin_user_id" uuid not null,
  "subject_user_id" uuid not null,
  "action" text not null,
  "reason" text not null,
  "accessed_at" timestamp with time zone default now() not null
);
create table if not exists public."ai_model_pricing" (
  "model" text not null,
  "input_cost_per_million_usd" numeric(14,8),
  "output_cost_per_million_usd" numeric(14,8),
  "updated_at" timestamp with time zone default now() not null,
  "updated_by" uuid,
  "scheduled_input_cost_per_million_usd" numeric(14,8),
  "scheduled_output_cost_per_million_usd" numeric(14,8),
  "scheduled_effective_at" timestamp with time zone
);
create table if not exists public."ai_usage_events" (
  "id" bigint generated always as identity not null,
  "user_id" uuid not null,
  "service_key" text not null,
  "request_id" uuid not null,
  "attempt_no" smallint not null,
  "model" text not null,
  "tier" text not null,
  "consumed_at" timestamp with time zone default now() not null,
  "finished_at" timestamp with time zone,
  "provider_http_status" integer,
  "succeeded" boolean,
  "input_tokens" bigint,
  "output_tokens" bigint,
  "estimated_cost_usd" numeric(14,8)
);
create table if not exists public."ai_usage_limits" (
  "service_key" text not null,
  "individual_daily_limit" integer default 25 not null,
  "pro_seller_daily_limit" integer default 50 not null,
  "requests_per_minute" integer default 3 not null,
  "updated_at" timestamp with time zone default now() not null,
  "updated_by" uuid
);
create table if not exists public."ai_usage_settings" (
  "id" smallint default 1 not null,
  "monthly_budget_usd" numeric(12,2),
  "updated_at" timestamp with time zone default now() not null,
  "updated_by" uuid
);
create table if not exists public."auction_audit_log" (
  "id" bigint generated always as identity not null,
  "auction_id" uuid,
  "product_id" uuid,
  "actor_id" uuid,
  "action" text not null,
  "old_status" text,
  "new_status" text,
  "note" text,
  "metadata" jsonb default '{}'::jsonb not null,
  "created_at" timestamp with time zone default now() not null
);
create table if not exists public."auction_bids" (
  "id" uuid default gen_random_uuid() not null,
  "auction_id" uuid not null,
  "bidder_id" uuid not null,
  "amount" numeric(12,2) not null,
  "max_amount" numeric(12,2) not null,
  "is_auto" boolean default false not null,
  "created_at" timestamp with time zone default now() not null
);
create table if not exists public."auction_settings" (
  "id" boolean default true not null,
  "admin_review_required" boolean default true not null,
  "updated_at" timestamp with time zone default now() not null
);
create table if not exists public."auction_watches" (
  "user_id" uuid not null,
  "auction_id" uuid not null,
  "created_at" timestamp with time zone default now() not null
);
create table if not exists public."bundle_order_items" (
  "id" uuid default gen_random_uuid() not null,
  "bundle_order_id" uuid not null,
  "product_id" uuid not null,
  "variant_id" uuid,
  "quantity" integer default 1 not null,
  "unit_price" numeric not null,
  "line_total" numeric,
  "created_at" timestamp with time zone default now() not null
);
create table if not exists public."bundle_orders" (
  "id" uuid default gen_random_uuid() not null,
  "buyer_id" uuid not null,
  "seller_id" uuid not null,
  "status" text default 'pending'::text not null,
  "subtotal" numeric not null,
  "discount_percent" numeric default 0 not null,
  "discount_amount" numeric default 0 not null,
  "total_price" numeric not null,
  "currency" text default 'EGP'::text not null,
  "total_pieces" integer not null,
  "delivery_service_area_id" uuid,
  "delivery_address" text,
  "delivery_landmark" text,
  "delivery_latitude" double precision,
  "delivery_longitude" double precision,
  "delivery_road_distance_km" numeric,
  "expires_at" timestamp with time zone,
  "reminder_sent_at" timestamp with time zone,
  "hold_expires_at" timestamp with time zone,
  "postponement_requested_at" timestamp with time zone,
  "postponement_requested_until" timestamp with time zone,
  "postponement_extension_count" integer default 0 not null,
  "stock_restored_at" timestamp with time zone,
  "cancellation_reason" text,
  "cancellation_note" text,
  "created_at" timestamp with time zone default now() not null,
  "updated_at" timestamp with time zone default now() not null
);
create table if not exists public."buyer_protection_claims" (
  "id" uuid default gen_random_uuid() not null,
  "order_id" uuid not null,
  "buyer_id" uuid not null,
  "seller_id" uuid not null,
  "reason" text not null,
  "description" text not null,
  "evidence_paths" text[] default '{}'::text[] not null,
  "status" text default 'open'::text not null,
  "seller_fault_confirmed" boolean,
  "return_shipping_fee_cents" bigint default 0 not null,
  "return_shipping_payer" text,
  "resolution_note" text,
  "created_at" timestamp with time zone default now() not null,
  "resolved_at" timestamp with time zone
);
create table if not exists public."cart_items" (
  "id" uuid default gen_random_uuid() not null,
  "user_id" uuid not null,
  "product_id" uuid not null,
  "variant_id" uuid,
  "quantity" integer default 1 not null,
  "created_at" timestamp with time zone default now() not null
);
create table if not exists public."categories" (
  "id" uuid default gen_random_uuid() not null,
  "parent_id" uuid,
  "name_ar" text not null,
  "name_en" text not null,
  "slug" text not null,
  "sort_order" integer default 0 not null,
  "is_active" boolean default true not null,
  "created_at" timestamp with time zone default now() not null,
  "name_fr" text not null,
  "search_name_ar_normalized" text generated always as (normalize_search_text(name_ar)) stored,
  "search_name_en_normalized" text generated always as (normalize_search_text(name_en)) stored,
  "search_name_fr_normalized" text generated always as (normalize_search_text(name_fr)) stored
);
create table if not exists public."conversations" (
  "id" uuid default gen_random_uuid() not null,
  "product_id" uuid not null,
  "buyer_id" uuid not null,
  "seller_id" uuid not null,
  "created_at" timestamp with time zone default now() not null,
  "last_message_at" timestamp with time zone default now() not null
);
create table if not exists public."device_tokens" (
  "id" uuid default gen_random_uuid() not null,
  "user_id" uuid not null,
  "token" text not null,
  "platform" text not null,
  "is_active" boolean default true not null,
  "created_at" timestamp with time zone default now() not null,
  "updated_at" timestamp with time zone default now() not null,
  "last_seen_at" timestamp with time zone default now() not null
);
create table if not exists public."favorites" (
  "id" uuid default gen_random_uuid() not null,
  "user_id" uuid not null,
  "product_id" uuid not null,
  "created_at" timestamp with time zone default now() not null
);
create table if not exists public."gender_change_requests" (
  "id" uuid default gen_random_uuid() not null,
  "member_id" uuid not null,
  "current_gender" text not null,
  "requested_gender" text not null,
  "reason" text,
  "status" text default 'pending'::text not null,
  "reviewed_by" uuid,
  "reviewed_at" timestamp with time zone,
  "admin_note" text,
  "created_at" timestamp with time zone default now() not null
);
create table if not exists public."hidden_finished_transactions" (
  "user_id" uuid not null,
  "transaction_kind" text not null,
  "transaction_id" uuid not null,
  "created_at" timestamp with time zone default now() not null
);
create table if not exists public."member_public_profiles" (
  "id" uuid not null,
  "first_name" text default 'عضو كنزة هب'::text not null,
  "avatar_url" text,
  "updated_at" timestamp with time zone default now() not null,
  "last_active_at" timestamp with time zone
);
create table if not exists public."messages" (
  "id" uuid default gen_random_uuid() not null,
  "conversation_id" uuid not null,
  "sender_id" uuid not null,
  "body" text default ''::text not null,
  "created_at" timestamp with time zone default now() not null,
  "read_at" timestamp with time zone,
  "image_storage_path" text
);
create table if not exists public."notifications" (
  "id" uuid default gen_random_uuid() not null,
  "user_id" uuid not null,
  "type" text not null,
  "title" text not null,
  "body" text not null,
  "data" jsonb default '{}'::jsonb not null,
  "event_key" text not null,
  "is_read" boolean default false not null,
  "read_at" timestamp with time zone,
  "created_at" timestamp with time zone default now() not null
);
create table if not exists public."payment_webhook_events" (
  "id" uuid default gen_random_uuid() not null,
  "provider" text not null,
  "event_id" text,
  "provider_transaction_id" text,
  "provider_order_id" text,
  "event_kind" text not null,
  "payload_hash" text not null,
  "payload" jsonb not null,
  "received_at" timestamp with time zone default now() not null,
  "processing_outcome" text default 'pending'::text not null,
  "processed_at" timestamp with time zone
);
create table if not exists public."payments" (
  "id" uuid default gen_random_uuid() not null,
  "order_id" uuid not null,
  "paymob_order_id" bigint,
  "paymob_intention_id" text,
  "integration_id" bigint,
  "merchant_order_id" text not null,
  "product_price_cents" bigint not null,
  "fee_percent" integer default 8 not null,
  "fee_cents" bigint not null,
  "delivery_fee_cents" bigint default 0 not null,
  "amount_cents" bigint not null,
  "currency" text default 'EGP'::text not null,
  "payment_method" text default 'card'::text not null,
  "paymob_transaction_id" bigint,
  "status" text default 'pending'::text not null,
  "creation_state" text default 'not_attempted'::text not null,
  "last_error" text,
  "created_at" timestamp with time zone default now() not null,
  "updated_at" timestamp with time zone default now() not null,
  "paid_at" timestamp with time zone,
  "provider" text default 'paymob'::text not null,
  "provider_order_id" text,
  "provider_payment_intent_id" text,
  "provider_integration_id" text,
  "provider_transaction_id" text,
  "buyer_protection_selected" boolean default false not null
);
create table if not exists public."paymob_webhook_events" (
  "id" uuid default gen_random_uuid() not null,
  "event_id" text,
  "paymob_transaction_id" bigint not null,
  "paymob_order_id" bigint not null,
  "event_kind" text not null,
  "payload_hash" text not null,
  "payload" jsonb not null,
  "received_at" timestamp with time zone default now() not null,
  "processing_outcome" text default 'pending'::text not null,
  "processed_at" timestamp with time zone
);
create table if not exists public."pro_seller_requests" (
  "id" uuid default gen_random_uuid() not null,
  "user_id" uuid not null,
  "requested_store_name" text not null,
  "store_type" text not null,
  "store_description" text,
  "status" text default 'pending'::text not null,
  "admin_note" text,
  "reviewed_by" uuid,
  "reviewed_at" timestamp with time zone,
  "created_at" timestamp with time zone default now() not null,
  "updated_at" timestamp with time zone default now() not null
);
create table if not exists public."product_auctions" (
  "id" uuid default gen_random_uuid() not null,
  "product_id" uuid not null,
  "seller_id" uuid not null,
  "starting_price" numeric(12,2) not null,
  "reserve_price" numeric(12,2),
  "buy_now_price" numeric(12,2),
  "bid_increment" numeric(12,2),
  "current_price" numeric(12,2),
  "current_bidder_id" uuid,
  "current_max_bid" numeric(12,2),
  "bid_count" integer default 0 not null,
  "status" text default 'active'::text not null,
  "starts_at" timestamp with time zone default now() not null,
  "ends_at" timestamp with time zone not null,
  "extension_count" integer default 0 not null,
  "winner_id" uuid,
  "winning_price" numeric(12,2),
  "order_id" uuid,
  "finalized_at" timestamp with time zone,
  "created_at" timestamp with time zone default now() not null,
  "updated_at" timestamp with time zone default now() not null,
  "duration_days" integer default 3 not null,
  "reviewed_by" uuid,
  "reviewed_at" timestamp with time zone,
  "review_note" text,
  "finalize_error" text,
  "finalize_failed_at" timestamp with time zone
);
create table if not exists public."product_images" (
  "id" uuid default gen_random_uuid() not null,
  "product_id" uuid not null,
  "storage_path" text not null,
  "alt_text" text,
  "sort_order" integer default 0 not null,
  "created_at" timestamp with time zone default now() not null
);
create table if not exists public."product_moderation" (
  "id" uuid default gen_random_uuid() not null,
  "product_id" uuid,
  "owner_id" uuid not null,
  "status" text default 'pending'::text not null,
  "result" jsonb,
  "reviewed_at" timestamp with time zone,
  "created_at" timestamp with time zone default now() not null,
  "updated_at" timestamp with time zone default now() not null,
  "attempt_count" integer default 0 not null,
  "next_retry_at" timestamp with time zone,
  "last_error" text,
  "retry_claim_hash" text,
  "retry_claim_expires_at" timestamp with time zone
);
create table if not exists public."product_offers" (
  "id" uuid default gen_random_uuid() not null,
  "product_id" uuid not null,
  "buyer_id" uuid not null,
  "seller_id" uuid not null,
  "offered_price" numeric(12,2) not null,
  "currency" text default 'EGP'::text not null,
  "status" text default 'pending'::text not null,
  "message" text,
  "created_at" timestamp with time zone default now() not null,
  "updated_at" timestamp with time zone default now() not null,
  "counter_price" numeric,
  "counter_message" text,
  "countered_at" timestamp with time zone,
  "delivery_service_area_id" uuid,
  "delivery_address" text,
  "delivery_landmark" text,
  "delivery_latitude" double precision,
  "delivery_longitude" double precision,
  "delivery_road_distance_km" numeric(7,2)
);
create table if not exists public."product_orders" (
  "id" uuid default gen_random_uuid() not null,
  "product_id" uuid not null,
  "buyer_id" uuid not null,
  "seller_id" uuid not null,
  "agreed_price" numeric(12,2) not null,
  "currency" text default 'EGP'::text not null,
  "status" text default 'pending'::text not null,
  "buyer_note" text,
  "created_at" timestamp with time zone default now() not null,
  "updated_at" timestamp with time zone default now() not null,
  "expires_at" timestamp with time zone,
  "reminder_sent_at" timestamp with time zone,
  "variant_id" uuid,
  "quantity" integer default 1 not null,
  "variant_color" text,
  "variant_size" text,
  "hold_expires_at" timestamp with time zone,
  "postponement_requested_at" timestamp with time zone,
  "postponement_requested_until" timestamp with time zone,
  "postponement_extension_count" integer default 0 not null,
  "stock_restored_at" timestamp with time zone,
  "cancellation_reason" text,
  "cancellation_note" text,
  "source_offer_id" uuid,
  "delivery_service_area_id" uuid,
  "delivery_address" text,
  "delivery_landmark" text,
  "delivery_latitude" double precision,
  "delivery_longitude" double precision,
  "delivery_road_distance_km" numeric(7,2),
  "payment_status" text default 'unpaid'::text not null,
  "paid_at" timestamp with time zone,
  "delivery_sla_deadline" timestamp with time zone,
  "admin_review_required" boolean default false not null,
  "admin_review_reason" text,
  "fulfillment_method" text default 'kenza_shipping'::text not null,
  "checkout_payment_method" text,
  "buyer_protection_selected" boolean default false not null,
  "protection_fee_cents" bigint default 0 not null,
  "shipping_fee_cents" bigint default 0 not null,
  "checkout_total_cents" bigint,
  "payment_due_at" timestamp with time zone,
  "payment_late_at" timestamp with time zone,
  "seller_protection_acknowledged" boolean default false not null,
  "seller_protection_acknowledged_at" timestamp with time zone,
  "seller_protection_policy_version" text,
  "buyer_received_at" timestamp with time zone,
  "protection_expires_at" timestamp with time zone,
  "protection_status" text default 'not_selected'::text not null,
  "cash_collection_status" text default 'not_applicable'::text not null,
  "cash_collected_at" timestamp with time zone,
  "cash_collection_reference" text,
  "pickup_address_snapshot" jsonb,
  "source_auction_id" uuid
);
create table if not exists public."product_pickup_points" (
  "product_id" uuid not null,
  "location" geometry(Point,4326) not null,
  "updated_at" timestamp with time zone default now() not null
);
create table if not exists public."product_variants" (
  "id" uuid default gen_random_uuid() not null,
  "product_id" uuid not null,
  "color" text,
  "size" text,
  "quantity" integer not null,
  "created_at" timestamp with time zone default now() not null
);
create table if not exists public."products" (
  "id" uuid default gen_random_uuid() not null,
  "owner_id" uuid not null,
  "category_id" uuid,
  "title" text not null,
  "description" text,
  "price" numeric(12,2) not null,
  "currency" text default 'EGP'::text not null,
  "status" text default 'draft'::text not null,
  "created_at" timestamp with time zone default now() not null,
  "audience" text default 'all'::text not null,
  "custom_category_name" text,
  "search_title_normalized" text generated always as (normalize_search_text(title)) stored,
  "search_description_normalized" text generated always as (normalize_search_text(COALESCE(description, ''::text))) stored,
  "search_custom_category_normalized" text generated always as (normalize_search_text(COALESCE(custom_category_name, ''::text))) stored,
  "has_variants" boolean default false not null,
  "reserved_by_order_id" uuid,
  "condition" text,
  "location" text,
  "quantity" integer default 1 not null,
  "service_area_id" uuid,
  "size" text,
  "brand" text,
  "material" text,
  "defects" text,
  "frozen_by_account" boolean default false not null,
  "view_count" integer default 0 not null,
  "review_rejection_reason" text
);
create table if not exists public."profiles" (
  "id" uuid not null,
  "display_name" text,
  "avatar_url" text,
  "created_at" timestamp with time zone default now() not null,
  "gender" text,
  "adult_confirmed" boolean default false not null,
  "account_status" text default 'active'::text not null,
  "deletion_requested_at" timestamp with time zone,
  "date_of_birth" date,
  "frozen_at" timestamp with time zone,
  "suspended_at" timestamp with time zone,
  "suspension_reason" text
);
create table if not exists public."push_notification_deliveries" (
  "notification_id" uuid not null,
  "device_token_id" uuid not null,
  "status" text default 'processing'::text not null,
  "attempts" integer default 1 not null,
  "claimed_at" timestamp with time zone default now() not null,
  "sent_at" timestamp with time zone,
  "last_error" text
);
create table if not exists public."saved_searches" (
  "id" uuid default gen_random_uuid() not null,
  "user_id" uuid not null,
  "query" text not null,
  "created_at" timestamp with time zone default now() not null
);
create table if not exists public."search_synonyms" (
  "id" uuid default gen_random_uuid() not null,
  "canonical_term" text not null,
  "alias_term" text not null,
  "language_code" text not null,
  "category_id" uuid,
  "is_active" boolean default true not null,
  "created_at" timestamp with time zone default now() not null,
  "normalized_canonical" text generated always as (normalize_search_text(canonical_term)) stored,
  "normalized_alias" text generated always as (normalize_search_text(alias_term)) stored
);
create table if not exists public."seller_bundle_tiers" (
  "id" uuid default gen_random_uuid() not null,
  "seller_id" uuid not null,
  "min_items" integer not null,
  "discount_percent" numeric not null,
  "is_active" boolean default true not null,
  "created_at" timestamp with time zone default now() not null,
  "updated_at" timestamp with time zone default now() not null
);
create table if not exists public."seller_follows" (
  "follower_id" uuid not null,
  "seller_id" uuid not null,
  "created_at" timestamp with time zone default now() not null
);
create table if not exists public."seller_invites" (
  "id" uuid default gen_random_uuid() not null,
  "token_hash" text not null,
  "email" text,
  "store_name_hint" text,
  "max_products" integer default 50 not null,
  "expires_at" timestamp with time zone default (now() + '14 days'::interval) not null,
  "redeemed_by" uuid,
  "redeemed_at" timestamp with time zone,
  "created_by" uuid,
  "created_at" timestamp with time zone default now() not null,
  "revoked_at" timestamp with time zone
);
create table if not exists public."seller_phone_badge_status" (
  "seller_id" uuid not null,
  "verified_at" timestamp with time zone not null
);
create table if not exists public."seller_pickup_addresses" (
  "user_id" uuid not null,
  "address" text not null,
  "landmark" text,
  "contact_phone" text not null,
  "pickup_instructions" text,
  "latitude" double precision not null,
  "longitude" double precision not null,
  "created_at" timestamp with time zone default now() not null,
  "updated_at" timestamp with time zone default now() not null
);
create table if not exists public."seller_public_locations" (
  "seller_id" uuid not null,
  "governorate" text not null,
  "city" text not null,
  "area" text,
  "created_at" timestamp with time zone default now() not null,
  "updated_at" timestamp with time zone default now() not null
);
create table if not exists public."seller_reviews" (
  "id" uuid default gen_random_uuid() not null,
  "order_id" uuid not null,
  "buyer_id" uuid not null,
  "seller_id" uuid not null,
  "rating" smallint not null,
  "comment" text,
  "status" text default 'published'::text not null,
  "created_at" timestamp with time zone default now() not null
);
create table if not exists public."seller_settlements" (
  "id" uuid default gen_random_uuid() not null,
  "order_id" uuid not null,
  "seller_id" uuid not null,
  "amount_cents" bigint not null,
  "currency" text default 'EGP'::text not null,
  "status" text default 'on_hold'::text not null,
  "eligible_at" timestamp with time zone,
  "paid_at" timestamp with time zone,
  "provider_transfer_reference" text,
  "last_error" text,
  "created_at" timestamp with time zone default now() not null,
  "updated_at" timestamp with time zone default now() not null
);
create table if not exists public."seller_verifications" (
  "id" uuid default gen_random_uuid() not null,
  "seller_id" uuid not null,
  "verification_type" text not null,
  "status" text default 'pending'::text not null,
  "submitted_at" timestamp with time zone default now() not null,
  "reviewed_at" timestamp with time zone,
  "reviewed_by" uuid,
  "updated_at" timestamp with time zone default now() not null
);
create table if not exists public."service_areas" (
  "id" uuid default gen_random_uuid() not null,
  "name_ar" text not null,
  "name_en" text,
  "name_fr" text,
  "governorate" text not null,
  "city" text not null,
  "boundary" geometry(MultiPolygon,4326),
  "is_active" boolean default false not null,
  "created_at" timestamp with time zone default now() not null,
  "updated_at" timestamp with time zone default now() not null,
  "max_road_distance_km" numeric(6,2),
  "center" geometry(Point,4326)
);
create table if not exists public."stores" (
  "id" uuid default gen_random_uuid() not null,
  "owner_id" uuid not null,
  "store_name" text not null,
  "store_type" text not null,
  "description" text,
  "logo_url" text,
  "banner_url" text,
  "status" text default 'active'::text not null,
  "created_at" timestamp with time zone default now() not null,
  "updated_at" timestamp with time zone default now() not null,
  "facebook_url" text,
  "instagram_url" text,
  "slug" text not null,
  "activity_area" text
);
create table if not exists public."user_blocks" (
  "blocker_id" uuid not null,
  "blocked_id" uuid not null,
  "created_at" timestamp with time zone default now() not null
);
create table if not exists public."user_consents" (
  "id" uuid default gen_random_uuid() not null,
  "user_id" uuid not null,
  "consent_type" text not null,
  "policy_version" text not null,
  "app_version" text not null,
  "accepted_at" timestamp with time zone default now() not null,
  "withdrawn_at" timestamp with time zone,
  "screen_name" text not null,
  "created_at" timestamp with time zone default now() not null
);
create table if not exists public."user_reports" (
  "id" uuid default gen_random_uuid() not null,
  "reporter_id" uuid not null,
  "reported_user_id" uuid,
  "product_id" uuid,
  "reason" text not null,
  "details" text,
  "status" text default 'open'::text not null,
  "resolution_note" text,
  "reviewed_by" uuid,
  "reviewed_at" timestamp with time zone,
  "created_at" timestamp with time zone default now() not null
);

comment on table public."payments" is 'Paymob payment attempts (phase 1: cards, single orders). One row per attempt; history is never deleted. Written by service_role only (Edge Functions / RPCs); the client reads via the order_payment_summary view only.';
comment on table public."paymob_webhook_events" is 'Append-only log of Paymob webhook callbacks. Raw data (event_id, transaction/order ids, event_kind, payload_hash, payload, received_at) is NEVER modified or deleted — the trigger below blocks any UPDATE of those columns and any DELETE; only processed_at and processing_outcome may change. service_role has column-level UPDATE on those two fields only. Deduplication: event_id when available (reliable, unique index); else the (paymob_transaction_id, event_kind, payload_hash) lookup, which catches exact re-deliveries only and cannot distinguish two independent identical-payload events — a colliding second event is INSERTED and marked needs_review for a human to decide, never silently dropped. Dedup is enforced by the phase-2 RPC (advisory lock + lookup + outcome marking), not by a unique index on the fallback key. No client access.';
comment on table public."seller_pickup_addresses" is 'Private seller courier pickup address. Not exposed on public seller profiles.';
comment on view public."order_payment_summary" is 'Safe payment-status read path for buyer/seller. Exposes ONLY the breakdown and the status — no Paymob identifiers (no paymob_order_id, paymob_intention_id, paymob_transaction_id, integration_id) and no webhook payloads. Row filter: the caller must be the buyer or the seller of the order. security_invoker = false (runs as owner, postgres); security_barrier = true (the planner cannot push caller predicates below the view''s own buyer/seller filter). Owner pinned explicitly to postgres. service_role reads the raw tables instead.';
comment on view public."payment_attempts_needing_review" is 'Attempts needing a manual review: unknown creation, authorized-only, refund_required, void_required. Server-side only: SELECT granted explicitly to service_role; anon/authenticated/public have no access. Owner pinned explicitly to postgres (ALTER VIEW below); the view runs as owner (security_invoker = false) and security_barrier = true. No client access.';
comment on column public."payments"."merchant_order_id" is 'Idempotency key sent to Paymob as merchant_order_id (the attempt id). Reused when retrying an unknown creation.';
comment on column public."payments"."creation_state" is 'Whether the Paymob Intention is known to exist. unknown = ambiguous create failure; a retry is blocked until resolved (same merchant_order_id retry, dashboard check, or webhook). confirmed requires all three Paymob ids; any other state requires all three NULL.';
comment on column public."product_orders"."source_offer_id" is 'Offer accepted to create this order; null for direct purchase requests.';
comment on column public."product_orders"."payment_status" is 'Payment state, separate from order status. Server-managed; authenticated clients have no UPDATE privilege on this column. Updated only by trusted backend payment processing. unpaid / paid / refunded.';
comment on column public."product_orders"."delivery_sla_deadline" is 'Deadline for the seller to hand the product over (to the buyer or the courier): paid_at + 72 hours. Set when payment is confirmed. Overdue orders are flagged for admin review, never auto-refunded.';
comment on column public."product_orders"."admin_review_required" is 'True when the order needs a manual admin review (e.g. seller missed the 72h handover deadline). The order keeps its status; no automatic refund.';
comment on column public."products"."condition" is 'Seller-declared condition: new, like_new, good_used, used_with_defect; legacy used remains readable. Shown to the buyer before payment and used as the buyer-protection claim reference.';
comment on column public."products"."location" is 'Coarse seller-entered city or area only; never store a street address here.';
comment on column public."products"."quantity" is 'Available units for non-variant listings. Variant listings use product_variants.quantity.';
comment on column public."service_areas"."max_road_distance_km" is 'Maximum driving-route distance from this operational area center to the buyer delivery point, in kilometers. NULL means not configured.';
comment on column public."service_areas"."center" is 'Approximate public operational center used as the ORS routing origin; not a seller or buyer location.';

-- ============================================================
-- Functions (SECURITY DEFINER وsearch_path جوه كل تعريف)
-- ============================================================

set check_function_bodies = off;

CREATE OR REPLACE FUNCTION public.accept_product_offer(p_offer_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_offer public.product_offers%ROWTYPE;
  v_product_status text;
  v_has_variants boolean;
  v_quantity integer;
  v_order_id uuid;
  v_buyer_id uuid;
  v_product_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  -- Acquire the same product/buyer advisory lock before locking the offer or
  -- product row, matching direct order creation and counteroffer handling.
  SELECT buyer_id, product_id INTO v_buyer_id, v_product_id
  FROM public.product_offers
  WHERE id = p_offer_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Pending offer not found' USING ERRCODE = '23514';
  END IF;
  PERFORM pg_advisory_xact_lock(
    hashtextextended(v_product_id::text || ':' || v_buyer_id::text, 0)
  );

  SELECT * INTO v_offer FROM public.product_offers WHERE id = p_offer_id FOR UPDATE;
  IF NOT FOUND OR v_offer.status <> 'pending'
     OR v_offer.buyer_id <> v_buyer_id OR v_offer.product_id <> v_product_id THEN
    RAISE EXCEPTION 'Pending offer not found' USING ERRCODE = '23514';
  END IF;

  IF auth.uid() = v_offer.seller_id THEN
    -- The seller accepts the buyer's original offer.
    NULL;
  ELSIF auth.uid() = v_offer.buyer_id AND v_offer.counter_price IS NOT NULL THEN
    -- The buyer accepts the seller's counteroffer.
    NULL;
  ELSE
    RAISE EXCEPTION 'Only the seller or the recipient of a counteroffer can accept'
      USING ERRCODE = '42501';
  END IF;

  SELECT status, has_variants, quantity
    INTO v_product_status, v_has_variants, v_quantity
  FROM public.products
  WHERE id = v_offer.product_id AND owner_id = v_offer.seller_id
  FOR UPDATE;

  IF NOT FOUND OR v_product_status <> 'published' OR v_has_variants OR v_quantity < 1 THEN
    RAISE EXCEPTION 'This product is no longer available for this offer' USING ERRCODE = '23514';
  END IF;

  UPDATE public.product_offers
  SET status = 'accepted'
  WHERE id = p_offer_id AND status = 'pending';

  INSERT INTO public.product_orders(product_id, source_offer_id, quantity)
  VALUES (v_offer.product_id, p_offer_id, 1)
  RETURNING id INTO v_order_id;

  UPDATE public.product_orders
  SET status = 'accepted'
  WHERE id = v_order_id;

  RETURN v_order_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.accept_product_offer_with_delivery(p_offer_id uuid, p_actor_id uuid, p_verified_road_distance_km numeric)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_offer public.product_offers%rowtype;
  v_area_limit numeric;
  v_order_id uuid;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role'
     and (auth.uid() is null or auth.uid() <> p_actor_id) then
    raise exception 'Authenticated actor does not match the session' using errcode = '42501';
  end if;

  if p_actor_id is null or p_offer_id is null or p_verified_road_distance_km is null
     or p_verified_road_distance_km <= 0 then
    raise exception 'Invalid offer acceptance request' using errcode='22023';
  end if;

  select buyer_id, product_id into v_offer.buyer_id, v_offer.product_id
  from public.product_offers where id=p_offer_id;
  if not found then raise exception 'Pending offer not found' using errcode='23514'; end if;

  perform pg_advisory_xact_lock(
    hashtextextended(v_offer.product_id::text || ':' || v_offer.buyer_id::text,0)
  );

  select * into v_offer from public.product_offers where id=p_offer_id for update;
  if not found or v_offer.status <> 'pending' then
    raise exception 'Pending offer not found' using errcode='23514';
  end if;

  if not (p_actor_id=v_offer.seller_id or
      (p_actor_id=v_offer.buyer_id and v_offer.counter_price is not null)) then
    raise exception 'Only the seller or the recipient of a counteroffer can accept'
      using errcode='42501';
  end if;

  if v_offer.delivery_service_area_id is null or v_offer.delivery_address is null
     or v_offer.delivery_latitude is null or v_offer.delivery_longitude is null then
    raise exception 'Buyer must resubmit this offer with a delivery address' using errcode='23514';
  end if;

  select a.max_road_distance_km into v_area_limit
  from public.service_areas a
  where a.id=v_offer.delivery_service_area_id and a.is_active
    and a.center is not null and a.max_road_distance_km is not null;

  if not found or p_verified_road_distance_km > v_area_limit then
    raise exception 'Delivery address is outside active service coverage' using errcode='23514';
  end if;

  perform pg_catalog.set_config('request.jwt.claim.sub',p_actor_id::text,true);
  perform pg_catalog.set_config('request.jwt.claim.role','authenticated',true);
  perform pg_catalog.set_config('kenza.delivery_verified','true',true);

  update public.product_offers set status='accepted'
  where id=p_offer_id and status='pending';

  insert into public.product_orders(
    product_id,source_offer_id,quantity,delivery_service_area_id,delivery_address,
    delivery_landmark,delivery_latitude,delivery_longitude,delivery_road_distance_km
  ) values (
    v_offer.product_id,p_offer_id,1,v_offer.delivery_service_area_id,v_offer.delivery_address,
    v_offer.delivery_landmark,v_offer.delivery_latitude,v_offer.delivery_longitude,
    p_verified_road_distance_km
  ) returning id into v_order_id;

  update public.product_orders set status='accepted' where id=v_order_id;
  return v_order_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.accept_protected_product_order(p_order_id uuid, p_policy_version text DEFAULT 'buyer-protection-v1'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_order public.product_orders%rowtype;
begin
  select * into v_order from public.product_orders where id=p_order_id for update;
  if not found then raise exception 'order_not_found' using errcode='P0002'; end if;
  if auth.uid() is null or auth.uid()<>v_order.seller_id then
    raise exception 'not_order_seller' using errcode='42501';
  end if;
  if v_order.status<>'pending' then raise exception 'order_not_pending' using errcode='23514'; end if;
  if v_order.buyer_protection_selected is distinct from true then
    raise exception 'order_does_not_require_protection_acknowledgement' using errcode='23514';
  end if;
  if p_policy_version is null or length(trim(p_policy_version))=0 then
    raise exception 'policy_version_required' using errcode='22023';
  end if;
  update public.product_orders
     set seller_protection_acknowledged=true,
         seller_protection_acknowledged_at=now(),
         seller_protection_policy_version=p_policy_version,
         status='accepted',updated_at=now()
   where id=p_order_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_auction_stats()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_result jsonb;
begin
  if not public.is_kenza_admin() then
    raise exception 'admin_only' using errcode = '42501';
  end if;
  select jsonb_build_object(
    'admin_review_required', coalesce(
      (select admin_review_required from public.auction_settings where id),
      true),
    'pending_review', count(*) filter (where a.status = 'pending_review'),
    'active', count(*) filter (where a.status = 'active'),
    'ending_soon_24h', count(*) filter (
      where a.status = 'active' and a.ends_at > now()
        and a.ends_at <= now() + interval '24 hours'),
    'ended_won', count(*) filter (where a.status = 'ended_won'),
    'ended_no_sale', count(*) filter (where a.status = 'ended_no_sale'),
    'ended_unpaid', count(*) filter (where a.status = 'ended_unpaid'),
    'rejected', count(*) filter (where a.status = 'rejected'),
    'awaiting_payment', count(*) filter (
      where a.status = 'ended_won' and exists (
        select 1 from public.product_orders o
         where o.id = a.order_id and o.payment_status = 'unpaid'
           and o.status = 'accepted')),
    'finalize_failures', count(*) filter (
      where a.finalize_error is not null),
    'total_bids', coalesce(sum(a.bid_count), 0),
    'gross_winning_value', coalesce(sum(a.winning_price)
                             filter (where a.status = 'ended_won'), 0)
  ) into v_result
  from public.product_auctions a;
  return v_result;
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_clear_order_review(p_order_id uuid, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform public.require_kenza_admin();
  update public.product_orders
     set admin_review_required = false, updated_at = now()
   where id = p_order_id and admin_review_required;
  if not found then
    raise exception 'order_not_awaiting_review' using errcode = '23514';
  end if;
  perform public.log_admin_action(
    'clear_order_review', 'product_order', p_order_id::text, p_note);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_dashboard_overview()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform public.require_kenza_admin();
  return jsonb_build_object(
    'users', (select count(*) from public.profiles),
    'suspended_users', (select count(*) from public.profiles
                        where account_status = 'suspended'),
    'published_products', (select count(*) from public.products
                           where status = 'published'),
    'open_reports', (select count(*) from public.user_reports
                     where status in ('open', 'under_review')),
    'open_claims', (select count(*) from public.buyer_protection_claims
                    where status in ('open', 'under_review')),
    'orders_needing_review', (select count(*) from public.product_orders
                              where admin_review_required),
    'pending_pro_seller_requests', (select count(*) from public.pro_seller_requests
                                    where status = 'pending'),
    'pending_gender_requests', (select count(*) from public.gender_change_requests
                                where status = 'pending'),
    'pending_deletion_requests', (select count(*) from public.account_deletion_requests
                                  where status in ('pending', 'processing')),
    'settlements_on_hold', (select count(*) from public.seller_settlements
                            where status = 'on_hold'),
    'settlements_eligible', (select count(*) from public.seller_settlements
                             where status = 'eligible')
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_auction_audit(p_auction_id uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_kenza_admin() then
    raise exception 'admin_only' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(row_to_json(t)) from (
    select l.id, l.auction_id, l.product_id, l.actor_id,
           pr.display_name as actor_name, l.action, l.old_status,
           l.new_status, l.note, l.metadata, l.created_at,
           p.title as product_title
      from public.auction_audit_log l
      left join public.profiles pr on pr.id = l.actor_id
      left join public.products p on p.id = l.product_id
     where p_auction_id is null or l.auction_id = p_auction_id
     order by l.created_at desc, l.id desc
     limit greatest(1, least(coalesce(p_limit, 100), 200))) t),
    '[]'::jsonb);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_claims(p_limit integer DEFAULT 50)
 RETURNS TABLE(id uuid, reason text, description text, status text, buyer_name text, seller_name text, product_title text, created_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform public.require_kenza_admin();
  return query
  select c.id, c.reason, c.description, c.status, b.display_name,
         s.display_name, pr.title, c.created_at
  from public.buyer_protection_claims c
  join public.product_orders o on o.id = c.order_id
  left join public.products pr on pr.id = o.product_id
  left join public.profiles b on b.id = c.buyer_id
  left join public.profiles s on s.id = c.seller_id
  order by (c.status in ('open', 'under_review')) desc, c.created_at desc
  limit least(greatest(coalesce(p_limit, 50), 1), 200);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_deletion_requests(p_limit integer DEFAULT 50)
 RETURNS TABLE(id uuid, display_name text, status text, requested_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform public.require_kenza_admin();
  return query
  select d.id, p.display_name, d.status, d.requested_at
  from public.account_deletion_requests d
  left join public.profiles p on p.id = d.user_id
  order by d.requested_at desc
  limit least(greatest(coalesce(p_limit, 50), 1), 200);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_orders(p_only_review boolean DEFAULT false, p_limit integer DEFAULT 50)
 RETURNS TABLE(id uuid, product_title text, buyer_name text, seller_name text, agreed_price numeric, status text, payment_status text, protection_status text, admin_review_required boolean, admin_review_reason text, created_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform public.require_kenza_admin();
  return query
  select o.id, pr.title, b.display_name, s.display_name, o.agreed_price,
         o.status, o.payment_status, o.protection_status,
         o.admin_review_required, o.admin_review_reason, o.created_at
  from public.product_orders o
  left join public.products pr on pr.id = o.product_id
  left join public.profiles b on b.id = o.buyer_id
  left join public.profiles s on s.id = o.seller_id
  where not coalesce(p_only_review, false) or o.admin_review_required
  order by o.admin_review_required desc, o.created_at desc
  limit least(greatest(coalesce(p_limit, 50), 1), 200);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_pending_auctions(p_limit integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.is_kenza_admin() then
    raise exception 'admin_only' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(row_to_json(t)) from (
    select a.id, a.product_id, a.seller_id, a.starting_price,
           a.reserve_price is not null as has_reserve,
           a.buy_now_price, a.duration_days, a.created_at,
           p.title as product_title, p.description as product_description,
           p.condition as product_condition, pr.display_name as seller_name,
           (select pi.storage_path from public.product_images pi
             where pi.product_id = p.id
             order by pi.sort_order asc, pi.created_at asc limit 1)
             as product_image_path
      from public.product_auctions a
      join public.products p on p.id = a.product_id
      left join public.profiles pr on pr.id = a.seller_id
     where a.status = 'pending_review' order by a.created_at asc
     limit greatest(1, least(coalesce(p_limit, 100), 200))) t), '[]'::jsonb);
end; $function$;

CREATE OR REPLACE FUNCTION public.admin_list_products(p_search text DEFAULT NULL::text, p_limit integer DEFAULT 50)
 RETURNS TABLE(id uuid, title text, price numeric, status text, owner_name text, created_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform public.require_kenza_admin();
  return query
  select pr.id, pr.title, pr.price, pr.status, p.display_name, pr.created_at
  from public.products pr
  left join public.profiles p on p.id = pr.owner_id
  where nullif(trim(coalesce(p_search, '')), '') is null
     or pr.title ilike '%' || trim(p_search) || '%'
  order by pr.created_at desc
  limit least(greatest(coalesce(p_limit, 50), 1), 200);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_reports(p_limit integer DEFAULT 50)
 RETURNS TABLE(id uuid, reason text, details text, status text, reporter_name text, reported_name text, product_title text, created_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform public.require_kenza_admin();
  return query
  select r.id, r.reason, r.details, r.status, rp.display_name,
         dp.display_name, pr.title, r.created_at
  from public.user_reports r
  left join public.profiles rp on rp.id = r.reporter_id
  left join public.profiles dp on dp.id = r.reported_user_id
  left join public.products pr on pr.id = r.product_id
  order by (r.status in ('open', 'under_review')) desc, r.created_at desc
  limit least(greatest(coalesce(p_limit, 50), 1), 200);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_list_users(p_search text DEFAULT NULL::text, p_limit integer DEFAULT 50)
 RETURNS TABLE(id uuid, display_name text, account_status text, created_at timestamp with time zone, product_count bigint, is_admin boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform public.require_kenza_admin();
  return query
  select p.id, p.display_name, p.account_status, p.created_at,
         (select count(*) from public.products pr where pr.owner_id = p.id),
         exists (select 1 from public.admin_accounts a
                 where a.user_id = p.id and a.is_active)
  from public.profiles p
  where nullif(trim(coalesce(p_search, '')), '') is null
     or p.display_name ilike '%' || trim(p_search) || '%'
  order by p.created_at desc
  limit least(greatest(coalesce(p_limit, 50), 1), 200);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_review_auction(p_auction_id uuid, p_approve boolean, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  a public.product_auctions%rowtype;
  v_product public.products%rowtype;
  v_product_id uuid;
begin
  if not public.is_kenza_admin() then
    raise exception 'admin_only' using errcode = '42501';
  end if;
  select product_id into v_product_id from public.product_auctions
   where id = p_auction_id;
  if v_product_id is null then
    raise exception 'auction_not_pending_review' using errcode = '23514';
  end if;
  perform public.auction_product_lock(v_product_id);
  select * into a from public.product_auctions
   where id = p_auction_id for update;
  if not found or a.status <> 'pending_review' then
    raise exception 'auction_not_pending_review' using errcode = '23514';
  end if;
  select * into v_product from public.products where id = a.product_id;
  if p_approve then
    select * into v_product from public.products
     where id = a.product_id for update;
    if not found
       or v_product.owner_id <> a.seller_id
       or v_product.status not in ('published', 'draft')
       or coalesce(v_product.frozen_by_account, false)
       or v_product.has_variants
       or v_product.quantity <> 1
       or v_product.reserved_by_order_id is not null
       or not exists (select 1 from public.profiles
                       where id = a.seller_id
                         and account_status = 'active'
                         and frozen_at is null)
       or exists (select 1 from public.product_orders
                   where product_id = a.product_id
                     and status in ('pending', 'accepted', 'delivered'))
       or exists (select 1 from public.product_offers
                   where product_id = a.product_id
                     and status in ('pending', 'accepted'))
       or exists (select 1 from public.bundle_order_items bi
                   join public.bundle_orders bo
                     on bo.id = bi.bundle_order_id
                  where bi.product_id = a.product_id
                    and bo.status in ('pending', 'accepted', 'delivered'))
    then
      raise exception 'auction_review_product_invalid'
        using errcode = '23514';
    end if;
    update public.product_auctions set status = 'active', starts_at = now(),
      ends_at = now() + make_interval(days => duration_days),
      reviewed_by = (select auth.uid()), reviewed_at = now(),
      review_note = nullif(trim(coalesce(p_note, '')), ''),
      updated_at = now()
     where id = a.id returning * into a;
    perform public.auction_notify(a.seller_id, 'auction_approved',
      'تمت الموافقة على المزاد',
      'مزاد «' || coalesce(v_product.title, '')
        || '» اتوافق عليه وبقى ظاهر للمشترين.', a, 'review_approved');
  else
    if nullif(trim(coalesce(p_note, '')), '') is null then
      raise exception 'auction_review_reason_required'
        using errcode = '22023';
    end if;
    update public.product_auctions set status = 'rejected',
      finalized_at = now(), reviewed_by = (select auth.uid()),
      reviewed_at = now(), review_note = trim(p_note), updated_at = now()
     where id = a.id returning * into a;
    perform public.auction_notify(a.seller_id, 'auction_rejected',
      'لم تتم الموافقة على المزاد',
      'مزاد «' || coalesce(v_product.title, '') || '» ما اتوافقش عليه. سبب الرفض: '
        || trim(p_note), a, 'review_rejected');
  end if;
  return public.auction_public_json(a);
end; $function$;

CREATE OR REPLACE FUNCTION public.admin_review_report(p_report_id uuid, p_status text, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform public.require_kenza_admin();
  if p_status not in ('under_review', 'resolved', 'rejected') then
    raise exception 'invalid_report_status' using errcode = '22023';
  end if;
  update public.user_reports
     set status = p_status,
         resolution_note = nullif(trim(coalesce(p_note, '')), ''),
         reviewed_by = (select auth.uid()),
         reviewed_at = now()
   where id = p_report_id and status in ('open', 'under_review');
  if not found then
    raise exception 'report_not_open' using errcode = '23514';
  end if;
  perform public.log_admin_action(
    'review_report_' || p_status, 'user_report', p_report_id::text, p_note);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_set_product_status(p_product_id uuid, p_status text, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_owner uuid; v_owner_status text;
begin
  perform public.require_kenza_admin();
  if p_status not in ('published', 'archived') then
    raise exception 'invalid_product_status' using errcode = '22023';
  end if;
  if p_status = 'archived'
     and nullif(trim(coalesce(p_reason, '')), '') is null then
    raise exception 'archive_reason_required' using errcode = '22023';
  end if;
  select owner_id into v_owner
  from public.products where id = p_product_id for update;
  if v_owner is null then
    raise exception 'product_not_found' using errcode = 'P0002';
  end if;
  if p_status = 'published' then
    select account_status into v_owner_status
    from public.profiles where id = v_owner;
    if v_owner_status <> 'active' then
      raise exception 'owner_not_active' using errcode = '23514';
    end if;
  end if;
  update public.products
     set status = p_status,
         frozen_by_account = case when p_status = 'published'
                                  then false else frozen_by_account end
   where id = p_product_id;
  perform public.log_admin_action(
    case when p_status = 'archived' then 'archive_product'
         else 'republish_product' end,
    'product', p_product_id::text, p_reason);
end;
$function$;

CREATE OR REPLACE FUNCTION public.admin_set_user_suspension(p_user_id uuid, p_suspend boolean, p_reason text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_status text;
begin
  perform public.require_kenza_admin();
  if p_user_id = (select auth.uid()) then
    raise exception 'cannot_suspend_self' using errcode = '23514';
  end if;
  if exists (select 1 from public.admin_accounts
             where user_id = p_user_id and is_active) then
    raise exception 'cannot_suspend_admin' using errcode = '23514';
  end if;
  select account_status into v_status
  from public.profiles where id = p_user_id for update;
  if v_status is null then
    raise exception 'user_not_found' using errcode = 'P0002';
  end if;
  if p_suspend then
    if nullif(trim(coalesce(p_reason, '')), '') is null then
      raise exception 'suspension_reason_required' using errcode = '22023';
    end if;
    if v_status not in ('active', 'frozen') then
      raise exception 'account_cannot_be_suspended' using errcode = '23514';
    end if;
    update public.profiles
       set account_status = 'suspended', suspended_at = now(),
           suspension_reason = trim(p_reason)
     where id = p_user_id;
    update public.products
       set status = 'archived', frozen_by_account = true
     where owner_id = p_user_id and status = 'published';
    update public.device_tokens
       set is_active = false, updated_at = now()
     where user_id = p_user_id;
    perform public.log_admin_action(
      'suspend_user', 'profile', p_user_id::text, p_reason);
  else
    if v_status <> 'suspended' then
      raise exception 'account_not_suspended' using errcode = '23514';
    end if;
    update public.profiles
       set account_status = 'active', suspended_at = null,
           suspension_reason = null, frozen_at = null
     where id = p_user_id;
    update public.products
       set status = 'published', frozen_by_account = false
     where owner_id = p_user_id and frozen_by_account = true
       and status = 'archived';
    perform public.log_admin_action(
      'reactivate_user', 'profile', p_user_id::text, p_reason);
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION public.apply_checkout_order_lifecycle()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if new.status is distinct from old.status then
    if old.status='pending' and new.status='accepted' then
      if new.buyer_protection_selected then
        if new.seller_protection_acknowledged is distinct from true then
          raise exception 'seller_protection_acknowledgement_required' using errcode='23514';
        end if;
        new.seller_protection_acknowledged_at:=coalesce(new.seller_protection_acknowledged_at,now());
        new.seller_protection_policy_version:=coalesce(new.seller_protection_policy_version,'buyer-protection-v1');
      end if;
      if new.checkout_payment_method in ('card','wallet','instapay') then
        new.payment_due_at:=now()+interval '24 hours';
      else
        new.payment_due_at:=null;
      end if;
    elsif old.status='delivered' and new.status='completed' then
      new.buyer_received_at:=now();
      if new.buyer_protection_selected then
        new.protection_status:='active';
        new.protection_expires_at:=now()+interval '48 hours';
      else
        new.protection_status:='not_selected';
        new.protection_expires_at:=null;
      end if;
    end if;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.apply_gender_change_request()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if old.status = 'pending' and new.status in ('approved','rejected') then
    if coalesce((auth.jwt() -> 'app_metadata' ->> 'role') = 'admin', false) = false then
      raise exception 'Only administrators can review gender change requests'
        using errcode = '42501';
    end if;
    if new.reviewed_by is distinct from auth.uid() or new.reviewed_at is null then
      raise exception 'Reviewer identity and review timestamp are required';
    end if;
    if new.status = 'approved' then
      update public.profiles
      set gender = new.requested_gender
      where id = new.member_id and gender = new.current_gender;
      if not found then
        raise exception 'Member gender changed or profile is unavailable';
      end if;
    end if;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.assign_default_buyer_role()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  insert into public.account_roles(user_id, role)
  values (new.id, 'buyer')
  on conflict (user_id, role) do nothing;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.auction_audit_trigger()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_action text;
begin
  if tg_op = 'INSERT' then
    insert into public.auction_audit_log
      (auction_id, product_id, actor_id, action, new_status, metadata)
    values (new.id, new.product_id, (select auth.uid()), 'submitted',
            new.status,
            jsonb_build_object(
              'starting_price', new.starting_price,
              'has_reserve', new.reserve_price is not null,
              'buy_now_price', new.buy_now_price,
              'duration_days', new.duration_days));
    return new;
  end if;
  if new.status is distinct from old.status then
    v_action := case
      when old.status = 'pending_review' and new.status = 'active'
        then 'approved'
      when old.status = 'pending_review' and new.status = 'rejected'
        then 'rejected'
      else 'status_changed' end;
    insert into public.auction_audit_log
      (auction_id, product_id, actor_id, action, old_status, new_status,
       note, metadata)
    values (new.id, new.product_id,
            coalesce((select auth.uid()), new.reviewed_by),
            v_action, old.status, new.status,
            case when v_action in ('approved', 'rejected')
                 then new.review_note end,
            jsonb_build_object(
              'bid_count', new.bid_count,
              'current_price', new.current_price,
              'winning_price', new.winning_price,
              'has_reserve', new.reserve_price is not null,
              'order_id', new.order_id));
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.auction_bid_increment(p_price numeric, p_custom numeric DEFAULT NULL::numeric)
 RETURNS numeric
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select case
    when p_custom is not null and p_custom > 0 then p_custom
    when coalesce(p_price, 0) < 100 then 5
    when p_price < 500 then 10
    when p_price < 1000 then 25
    when p_price < 5000 then 50
    when p_price < 10000 then 100
    else 250
  end;
$function$;

CREATE OR REPLACE FUNCTION public.auction_notify(p_user_id uuid, p_type text, p_title text, p_body text, p_auction product_auctions, p_event_suffix text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  insert into public.notifications (user_id, type, title, body, data, event_key)
  values (
    p_user_id, p_type, p_title, p_body,
    jsonb_build_object('auction_id', p_auction.id,
                       'product_id', p_auction.product_id,
                       'order_id', p_auction.order_id),
    'auction:' || p_auction.id::text || ':' || p_event_suffix
      || ':' || p_user_id::text
  )
  on conflict (event_key) do nothing;
$function$;

CREATE OR REPLACE FUNCTION public.auction_product_lock(p_product_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select pg_advisory_xact_lock(
    hashtextextended('auction-product:' || p_product_id::text, 0));
$function$;

CREATE OR REPLACE FUNCTION public.auction_public_json(a product_auctions)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select jsonb_build_object(
    'id', a.id,
    'product_id', a.product_id,
    'seller_id', a.seller_id,
    'starting_price', a.starting_price,
    'buy_now_price', a.buy_now_price,
    'buy_now_available',
      a.status = 'active' and a.ends_at > now()
      and a.bid_count = 0 and a.buy_now_price is not null,
    'has_reserve', a.reserve_price is not null,
    'reserve_met',
      a.reserve_price is null
      or (a.current_max_bid is not null
          and a.current_max_bid >= a.reserve_price),
    'current_price', a.current_price,
    'bid_count', a.bid_count,
    'unique_bidders_count', (
      select count(distinct b.bidder_id) from public.auction_bids b
       where b.auction_id = a.id),
    'watchers_count', (
      select count(*) from public.auction_watches w
       where w.auction_id = a.id),
    'increment_amount',
      public.auction_bid_increment(coalesce(a.current_price, a.starting_price),
                                   a.bid_increment),
    'min_next_bid', case
      when a.bid_count = 0 then a.starting_price
      else a.current_price + public.auction_bid_increment(a.current_price,
                                                          a.bid_increment)
    end,
    'status', a.status,
    'settling', a.status = 'active' and a.ends_at <= now(),
    'ending_soon',
      a.status = 'active' and a.ends_at > now()
      and a.ends_at <= now() + interval '1 hour',
    'starts_at', a.starts_at,
    'ends_at', a.ends_at,
    'server_now', now(),
    'seconds_remaining',
      greatest(0, floor(extract(epoch from (a.ends_at - now())))::bigint),
    'extension_count', a.extension_count,
    'winner_id', a.winner_id,
    'winning_price', a.winning_price,
    'order_id', a.order_id,
    'payment_due_at', case
      when (select auth.uid()) in (a.seller_id, a.winner_id)
      then (select coalesce(o.payment_due_at, o.hold_expires_at)
              from public.product_orders o where o.id = a.order_id)
      end,
    'order_payment_status', case
      when (select auth.uid()) in (a.seller_id, a.winner_id)
      then (select o.payment_status
              from public.product_orders o where o.id = a.order_id)
      end,
    'review_note', case
      when (select auth.uid()) = a.seller_id then a.review_note end,
    'is_seller', (select auth.uid()) = a.seller_id,
    'is_leader',
      a.current_bidder_id is not null
      and (select auth.uid()) = a.current_bidder_id,
    'is_winner',
      a.winner_id is not null
      and (select auth.uid()) = a.winner_id,
    'is_watching', exists (
      select 1 from public.auction_watches w
       where w.auction_id = a.id and w.user_id = (select auth.uid())),
    'my_max_bid', (
      select max(b.max_amount) from public.auction_bids b
       where b.auction_id = a.id and b.bidder_id = (select auth.uid()))
  );
$function$;

CREATE OR REPLACE FUNCTION public.auction_settings_audit_trigger()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if new.admin_review_required is distinct from old.admin_review_required then
    insert into public.auction_audit_log
      (actor_id, action, metadata)
    values ((select auth.uid()), 'review_setting_changed',
            jsonb_build_object(
              'admin_review_required', new.admin_review_required));
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.auction_viewer_allowed(p_product_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.products p
     where p.id = p_product_id
       and (p.owner_id = (select auth.uid())
            or (p.status = 'published'
                and (p.audience = 'all'
                     or exists (select 1 from public.profiles pr
                                 where pr.id = (select auth.uid())
                                   and ((p.audience = 'women_only'
                                         and pr.gender = 'female')
                                        or (p.audience = 'men_only'
                                            and pr.gender = 'male'))))))
  );
$function$;

CREATE OR REPLACE FUNCTION public.buy_now_auction(p_auction_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := (select auth.uid());
  a public.product_auctions%rowtype;
  v_product public.products%rowtype;
begin
  if v_uid is null then
    raise exception 'auction_login_required' using errcode = '42501';
  end if;
  select * into a from public.product_auctions
   where id = p_auction_id for update;
  if not found then
    raise exception 'auction_not_found' using errcode = 'P0002';
  end if;
  if a.status = 'active' and a.ends_at <= now() then
    raise exception 'auction_ended' using errcode = '23514';
  end if;
  if a.status <> 'active' or a.buy_now_price is null or a.bid_count > 0 then
    raise exception 'auction_buy_now_unavailable' using errcode = '23514';
  end if;
  if a.seller_id = v_uid then
    raise exception 'auction_own_listing' using errcode = '23514';
  end if;
  select * into v_product from public.products where id = a.product_id;
  if v_product.status <> 'published'
     or coalesce(v_product.frozen_by_account, false) then
    raise exception 'auction_listing_unavailable' using errcode = '23514';
  end if;
  if not public.auction_viewer_allowed(a.product_id) then
    raise exception 'auction_audience_restricted' using errcode = '42501';
  end if;
  if not exists (select 1 from public.profiles
                  where id = v_uid and account_status = 'active'
                    and frozen_at is null) then
    raise exception 'auction_account_not_active' using errcode = '42501';
  end if;

  insert into public.auction_bids (auction_id, bidder_id, amount, max_amount)
  values (a.id, v_uid, a.buy_now_price, a.buy_now_price);
  update public.product_auctions
     set status = 'ended_won', winner_id = v_uid,
         winning_price = buy_now_price, current_price = buy_now_price,
         current_bidder_id = v_uid, current_max_bid = buy_now_price,
         bid_count = bid_count + 1, finalized_at = now(), updated_at = now()
   where id = a.id and status = 'active' returning * into a;
  if a.id is null then
    raise exception 'auction_ended' using errcode = '23514';
  end if;
  perform public.create_auction_order(a);
  select * into a from public.product_auctions where id = a.id;
  perform public.auction_notify(
    v_uid, 'auction_won', 'اشتريت بسعر الشراء الفوري',
    'اشتريت «' || coalesce(v_product.title, '') || '» بسعر '
      || a.winning_price::text || ' ج.م. ادفع خلال ٢٤ ساعة من طلباتك.',
    a, 'won');
  perform public.auction_notify(
    a.seller_id, 'auction_sold', 'اتباع بسعر الشراء الفوري',
    'اتباع «' || coalesce(v_product.title, '') || '» بسعر الشراء الفوري '
      || a.winning_price::text || ' ج.م، واتعمل طلب للمشتري.',
    a, 'sold');
  return public.auction_public_json(a);
end;
$function$;

CREATE OR REPLACE FUNCTION public.cancel_accepted_bundle_order(p_bundle_order_id uuid, p_reason text, p_note text DEFAULT NULL::text)
 RETURNS bundle_orders
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_order public.bundle_orders;
begin
  -- NULL reason is rejected explicitly (the single-order RPC accepts a
  -- NULL reason from the buyer, and from a seller with a valid note).
  if p_reason is null then
    raise exception 'A cancellation reason is required' using errcode = '22023';
  end if;

  select * into v_order
    from public.bundle_orders
   where id = p_bundle_order_id
     and status = 'accepted'
     and ((select auth.uid()) = buyer_id or (select auth.uid()) = seller_id)
     for update;
  if not found then
    raise exception 'Accepted bundle order not found' using errcode = '23514';
  end if;

  if (select auth.uid()) = v_order.seller_id then
    if p_reason not in ('item_damaged', 'item_missing', 'stock_error') then
      raise exception 'Invalid seller cancellation reason' using errcode = '23514';
    end if;
    if p_note is null or length(btrim(p_note)) < 8 then
      raise exception 'Seller cancellation requires an explanation of at least 8 characters'
        using errcode = '23514';
    end if;
  end if;

  update public.bundle_orders
     set status = 'cancelled',
         cancellation_reason = p_reason,
         cancellation_note = p_note
   where id = p_bundle_order_id
  returning * into v_order;
  return v_order;
end;
$function$;

CREATE OR REPLACE FUNCTION public.cancel_accepted_order(p_order_id uuid, p_reason text, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_order public.product_orders%rowtype; v_is_buyer boolean;
begin
  if auth.uid() is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  select * into v_order from public.product_orders
   where id = p_order_id for update;
  if not found or auth.uid() not in (v_order.buyer_id, v_order.seller_id) then
    raise exception 'Order not found or not accessible' using errcode = '42501';
  end if;
  if v_order.status <> 'accepted' then
    raise exception 'Only accepted orders can be cancelled through this action'
      using errcode = '23514';
  end if;
  if v_order.payment_status = 'paid' then
    raise exception 'paid_order_cannot_be_cancelled' using errcode = '23514';
  end if;
  v_is_buyer := auth.uid() = v_order.buyer_id;
  if v_is_buyer then
    if p_reason <> 'buyer_request' then
      raise exception 'Invalid buyer cancellation reason' using errcode = '23514';
    end if;
  else
    if p_reason not in ('item_damaged', 'item_missing', 'stock_error')
       or p_note is null or length(btrim(p_note)) < 8 then
      raise exception 'Seller cancellation requires a valid reason and an explanation'
        using errcode = '23514';
    end if;
  end if;
  update public.product_orders
     set status = 'cancelled', cancellation_reason = p_reason,
         cancellation_note = nullif(btrim(p_note), '')
   where id = p_order_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.cancel_product_auction(p_auction_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := (select auth.uid());
  a public.product_auctions%rowtype;
  v_title text;
  v_recipient uuid;
begin
  select * into a from public.product_auctions
   where id = p_auction_id for update;
  if not found then
    raise exception 'auction_not_found' using errcode = 'P0002';
  end if;
  if a.seller_id <> v_uid then
    raise exception 'auction_not_your_product' using errcode = '42501';
  end if;
  if a.status not in ('pending_review', 'active') then
    raise exception 'auction_ended' using errcode = '23514';
  end if;
  if a.status = 'active' and a.bid_count > 0 then
    raise exception 'auction_cancel_has_bids' using errcode = '23514';
  end if;
  update public.product_auctions
     set status = 'cancelled', finalized_at = now(), updated_at = now()
   where id = a.id returning * into a;
  select title into v_title from public.products where id = a.product_id;
  for v_recipient in
    select user_id from public.auction_watches where auction_id = a.id
  loop
    perform public.auction_notify(
      v_recipient, 'auction_ended', 'اتلغى مزاد كنت بتتابعه',
      'البائع لغى مزاد «' || coalesce(v_title, '') || '» قبل أي مزايدة.',
      a, 'ended');
  end loop;
  return public.auction_public_json(a);
end;
$function$;

CREATE OR REPLACE FUNCTION public.claim_push_notification_delivery(p_notification_id uuid, p_device_token_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_claimed boolean := false;
begin
  insert into public.push_notification_deliveries
    (notification_id, device_token_id, status, attempts, claimed_at, sent_at, last_error)
  values
    (p_notification_id, p_device_token_id, 'processing', 1, now(), null, null)
  on conflict (notification_id, device_token_id)
  do update set
    status = 'processing',
    attempts = public.push_notification_deliveries.attempts + 1,
    claimed_at = now(),
    sent_at = null,
    last_error = null
  where public.push_notification_deliveries.status = 'failed'
     or (
       public.push_notification_deliveries.status = 'processing'
       and public.push_notification_deliveries.claimed_at < now() - interval '5 minutes'
     )
  returning true into v_claimed;

  return coalesce(v_claimed, false);
end;
$function$;

CREATE OR REPLACE FUNCTION public.clear_product_pickup_point(p_product_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  DELETE FROM public.product_pickup_points pp
  WHERE pp.product_id = p_product_id
    AND EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.id = pp.product_id AND p.owner_id = (SELECT auth.uid())
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.complete_first_login_consent(p_date_of_birth date, p_policy_version text, p_app_version text, p_marketing_consent boolean DEFAULT false)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;
  if p_policy_version is null or length(trim(p_policy_version)) = 0
     or p_app_version is null or length(trim(p_app_version)) = 0 then
    raise exception 'Policy and app version are required';
  end if;
  if p_date_of_birth is null
     or p_date_of_birth > (current_date - interval '18 years')::date then
    raise exception 'يجب أن يكون عمرك ١٨ سنة أو أكثر لإنشاء حساب، أو الحصول على موافقة ولي الأمر.';
  end if;

  update public.profiles
     set date_of_birth = p_date_of_birth,
         adult_confirmed = true
   where id = v_user_id;
  if not found then
    insert into public.profiles (id, date_of_birth, adult_confirmed)
    values (v_user_id, p_date_of_birth, true);
  end if;

  if not exists (
    select 1 from public.user_consents
     where user_id = v_user_id
       and consent_type = 'privacy'
       and policy_version = p_policy_version
       and withdrawn_at is null
  ) then
    insert into public.user_consents
      (user_id, consent_type, policy_version, app_version, screen_name)
    values (v_user_id, 'privacy', p_policy_version, p_app_version, 'first_login');
  end if;

  if coalesce(p_marketing_consent, false) and not exists (
    select 1 from public.user_consents
     where user_id = v_user_id
       and consent_type = 'marketing'
       and withdrawn_at is null
  ) then
    insert into public.user_consents
      (user_id, consent_type, policy_version, app_version, screen_name)
    values (v_user_id, 'marketing', p_policy_version, p_app_version, 'first_login');
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION public.confirm_cash_on_delivery_collection(p_order_id uuid, p_collected boolean, p_collection_reference text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_order public.product_orders%rowtype;
begin
  select * into v_order from public.product_orders where id=p_order_id for update;
  if not found then raise exception 'order_not_found' using errcode='P0002'; end if;
  if v_order.fulfillment_method<>'kenza_shipping'
     or v_order.checkout_payment_method<>'cash_on_delivery'
     or v_order.cash_collection_status not in ('pending','failed') then
    raise exception 'order_not_waiting_for_cash_collection' using errcode='23514';
  end if;
  if coalesce(p_collected,false) then
    update public.product_orders set
      cash_collection_status='collected',cash_collected_at=now(),
      cash_collection_reference=nullif(trim(p_collection_reference),''),
      payment_status='paid',paid_at=now(),updated_at=now()
    where id=p_order_id;
  else
    update public.product_orders set
      cash_collection_status='failed',admin_review_required=true,
      admin_review_reason='Cash on delivery collection failed',updated_at=now()
    where id=p_order_id;
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION public.consume_ai_usage_attempt(p_service_key text, p_request_id uuid, p_attempt_no integer, p_model text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_limit public.ai_usage_limits%rowtype;
  v_tier text;
  v_daily_limit integer;
  v_used integer;
  v_recent_requests integer;
  v_existing boolean;
  v_day_start timestamptz := date_trunc('day', now() at time zone 'utc') at time zone 'utc';
begin
  if v_user_id is null then
    raise exception 'Authentication required' using errcode='28000';
  end if;
  if p_service_key is null or p_service_key not in ('product_suggestions','image_review','image_search')
     or p_request_id is null or p_attempt_no is null or p_attempt_no < 1 or p_attempt_no > 20
     or p_model is null or p_model not in ('gemini-3.8-flash','gemini-3.5-flash-lite') then
    raise exception 'Invalid AI usage request' using errcode='22023';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(v_user_id::text, 0));
  select * into v_limit from public.ai_usage_limits where service_key=p_service_key;
  if not found then raise exception 'AI usage limit is not configured'; end if;

  select exists (
    select 1 from public.ai_usage_events
    where user_id=v_user_id and service_key=p_service_key
      and request_id=p_request_id and attempt_no=p_attempt_no
  ) into v_existing;
  if v_existing then
    select count(*)::integer into v_used from public.ai_usage_events
    where user_id=v_user_id and service_key=p_service_key and consumed_at >= v_day_start;
    v_tier := case when exists (
      select 1 from public.account_roles
      where user_id=v_user_id and role='pro_seller' and is_active=true
    ) then 'pro_seller' else 'individual' end;
    v_daily_limit := case when v_tier='pro_seller' then v_limit.pro_seller_daily_limit else v_limit.individual_daily_limit end;
    return jsonb_build_object('allowed',true,'already_recorded',true,'tier',v_tier,
      'daily_limit',v_daily_limit,'used',v_used,'remaining',greatest(0,v_daily_limit-v_used));
  end if;

  select count(*)::integer into v_used from public.ai_usage_events
  where user_id=v_user_id and service_key=p_service_key and consumed_at >= v_day_start;
  v_tier := case when exists (
    select 1 from public.account_roles
    where user_id=v_user_id and role='pro_seller' and is_active=true
  ) then 'pro_seller' else 'individual' end;
  v_daily_limit := case when v_tier='pro_seller' then v_limit.pro_seller_daily_limit else v_limit.individual_daily_limit end;

  if v_used >= v_daily_limit then
    return jsonb_build_object('allowed',false,'reason','daily_quota_exceeded','tier',v_tier,
      'daily_limit',v_daily_limit,'used',v_used,'remaining',0);
  end if;

  select count(distinct request_id)::integer into v_recent_requests
  from public.ai_usage_events
  where user_id=v_user_id and service_key=p_service_key
    and consumed_at >= now() - interval '60 seconds';
  if v_recent_requests >= v_limit.requests_per_minute then
    return jsonb_build_object('allowed',false,'reason','rate_limited','tier',v_tier,
      'daily_limit',v_daily_limit,'used',v_used,'remaining',greatest(0,v_daily_limit-v_used));
  end if;

  insert into public.ai_usage_events(user_id,service_key,request_id,attempt_no,model,tier)
  values(v_user_id,p_service_key,p_request_id,p_attempt_no,p_model,v_tier);

  return jsonb_build_object('allowed',true,'already_recorded',false,'tier',v_tier,
    'daily_limit',v_daily_limit,'used',v_used+1,'remaining',greatest(0,v_daily_limit-v_used-1));
end;
$function$;

CREATE OR REPLACE FUNCTION public.consume_ai_usage_attempt_for_user(p_user_id uuid, p_service_key text, p_request_id uuid, p_attempt_no integer, p_model text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_limit public.ai_usage_limits%rowtype;
  v_tier text;
  v_daily_limit integer;
  v_used integer;
  v_recent_requests integer;
  v_existing boolean;
  v_day_start timestamptz := date_trunc('day', now() at time zone 'utc') at time zone 'utc';
begin
  if p_user_id is null then
    raise exception 'User required' using errcode = '28000';
  end if;
  if p_service_key is null or p_service_key not in ('product_suggestions', 'image_review', 'image_search')
     or p_request_id is null or p_attempt_no is null or p_attempt_no < 1 or p_attempt_no > 20
     or p_model is null or p_model not in ('gemini-3.8-flash', 'gemini-3.5-flash-lite') then
    raise exception 'Invalid AI usage request' using errcode = '22023';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));
  select * into v_limit from public.ai_usage_limits where service_key = p_service_key;
  if not found then raise exception 'AI usage limit is not configured'; end if;

  v_tier := case when exists (
    select 1 from public.account_roles
    where user_id = p_user_id and role = 'pro_seller' and is_active = true
  ) then 'pro_seller' else 'individual' end;
  v_daily_limit := case when v_tier = 'pro_seller'
    then v_limit.pro_seller_daily_limit else v_limit.individual_daily_limit end;

  select exists (
    select 1 from public.ai_usage_events
    where user_id = p_user_id and service_key = p_service_key
      and request_id = p_request_id and attempt_no = p_attempt_no
  ) into v_existing;
  select count(*)::integer into v_used from public.ai_usage_events
  where user_id = p_user_id and service_key = p_service_key
    and consumed_at >= v_day_start;
  if v_existing then
    return jsonb_build_object('allowed', true, 'already_recorded', true, 'tier', v_tier,
      'daily_limit', v_daily_limit, 'used', v_used,
      'remaining', greatest(0, v_daily_limit - v_used));
  end if;

  if v_used >= v_daily_limit then
    return jsonb_build_object('allowed', false, 'reason', 'daily_quota_exceeded',
      'tier', v_tier, 'daily_limit', v_daily_limit, 'used', v_used, 'remaining', 0);
  end if;

  select count(distinct request_id)::integer into v_recent_requests
  from public.ai_usage_events
  where user_id = p_user_id and service_key = p_service_key
    and consumed_at >= now() - interval '60 seconds';
  if v_recent_requests >= v_limit.requests_per_minute then
    return jsonb_build_object('allowed', false, 'reason', 'rate_limited',
      'tier', v_tier, 'daily_limit', v_daily_limit, 'used', v_used,
      'remaining', greatest(0, v_daily_limit - v_used));
  end if;

  insert into public.ai_usage_events (user_id, service_key, request_id, attempt_no, model, tier)
  values (p_user_id, p_service_key, p_request_id, p_attempt_no, p_model, v_tier);

  return jsonb_build_object('allowed', true, 'already_recorded', false, 'tier', v_tier,
    'daily_limit', v_daily_limit, 'used', v_used + 1,
    'remaining', greatest(0, v_daily_limit - v_used - 1));
end;
$function$;

CREATE OR REPLACE FUNCTION public.counter_product_offer(p_offer_id uuid, p_counter_price numeric, p_counter_message text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_offer public.product_offers%ROWTYPE;
  v_status text;
  v_has_variants boolean;
  v_quantity integer;
  v_buyer_id uuid;
  v_product_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF p_counter_price IS NULL OR p_counter_price <= 0 THEN
    RAISE EXCEPTION 'Counteroffer price must be greater than zero' USING ERRCODE = '23514';
  END IF;

  -- Match the order-creation lock order: advisory lock first, then offer,
  -- then product. This avoids the accept-offer/direct-order deadlock cycle.
  SELECT buyer_id, product_id INTO v_buyer_id, v_product_id
  FROM public.product_offers
  WHERE id = p_offer_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Pending offer not found or not accessible' USING ERRCODE = '42501';
  END IF;
  PERFORM pg_advisory_xact_lock(
    hashtextextended(v_product_id::text || ':' || v_buyer_id::text, 0)
  );

  SELECT * INTO v_offer FROM public.product_offers WHERE id = p_offer_id FOR UPDATE;
  IF NOT FOUND OR v_offer.seller_id <> auth.uid() OR v_offer.status <> 'pending' THEN
    RAISE EXCEPTION 'Pending offer not found or not accessible' USING ERRCODE = '42501';
  END IF;

  -- Legacy offers created before delivery snapshots cannot be accepted
  -- (acceptance creates a delivery order), so countering one only creates
  -- a dead end for the buyer. Require a fresh offer with an address.
  IF v_offer.delivery_service_area_id IS NULL
     OR v_offer.delivery_address IS NULL
     OR v_offer.delivery_latitude IS NULL
     OR v_offer.delivery_longitude IS NULL THEN
    RAISE EXCEPTION 'offer_requires_delivery_address' USING ERRCODE = '23514';
  END IF;

  SELECT status, has_variants, quantity
    INTO v_status, v_has_variants, v_quantity
  FROM public.products
  WHERE id = v_offer.product_id AND owner_id = v_offer.seller_id
  FOR UPDATE;

  IF NOT FOUND OR v_status <> 'published' OR v_has_variants OR v_quantity < 1 THEN
    RAISE EXCEPTION 'This product is no longer available for a counteroffer' USING ERRCODE = '23514';
  END IF;

  UPDATE public.product_offers
  SET counter_price = p_counter_price,
      counter_message = NULLIF(btrim(p_counter_message), ''),
      countered_at = now(),
      updated_at = now()
  WHERE id = p_offer_id;

  PERFORM public.create_user_notification(
    v_offer.buyer_id,
    'new_offer',
    'عرض مضاد من البائع',
    'أرسل البائع عرضًا مضادًا على المنتج',
    jsonb_build_object('offer_id', p_offer_id, 'product_id', v_offer.product_id, 'counter_price', p_counter_price),
    'offer:' || p_offer_id::text || ':counter:' || extract(epoch FROM clock_timestamp())::text
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_auction_order(a product_auctions)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_order_id uuid;
begin
  select id into v_order_id from public.product_orders
   where source_auction_id = a.id;
  if v_order_id is not null then
    update public.product_auctions
       set order_id = v_order_id, updated_at = now()
     where id = a.id and order_id is distinct from v_order_id;
    return v_order_id;
  end if;
  insert into public.product_orders (
    product_id, quantity, fulfillment_method, checkout_payment_method,
    buyer_protection_selected, protection_fee_cents, shipping_fee_cents,
    checkout_total_cents, pickup_address_snapshot, protection_status,
    cash_collection_status, source_auction_id, source_offer_id, buyer_note
  ) values (
    a.product_id, 1, 'personal_pickup', 'card',
    false, 0, 0,
    round(a.winning_price * 100)::bigint, null, 'not_selected',
    'not_applicable', a.id, null, 'طلب مزاد كنزا'
  )
  on conflict (source_auction_id) where source_auction_id is not null
  do nothing
  returning id into v_order_id;
  if v_order_id is null then
    select id into v_order_id from public.product_orders
     where source_auction_id = a.id;
    return v_order_id;
  end if;
  -- Auction win replaces seller acceptance; this transition
  -- decrements stock, sets the 24h hold and payment_due_at.
  update public.product_orders set status = 'accepted' where id = v_order_id;
  update public.product_auctions
     set order_id = v_order_id, updated_at = now()
   where id = a.id;
  return v_order_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_delivery_bundle_order(p_buyer_id uuid, p_seller_id uuid, p_items jsonb, p_delivery_service_area_id uuid, p_delivery_address text, p_delivery_latitude double precision, p_delivery_longitude double precision, p_delivery_road_distance_km numeric, p_delivery_landmark text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_items jsonb;
  v_item jsonb;
  v_product_id uuid;
  v_variant_id uuid;
  v_qty integer;
  v_price numeric(12,2);
  v_product_quantity integer;
  v_has_variants boolean;
  v_product_status text;
  v_owner_id uuid;
  v_audience text;
  v_buyer_gender text;
  v_bundle_id uuid;
  v_subtotal numeric(12,2) := 0;
  v_discount_percent numeric(5,2) := 0;
  v_discount_amount numeric(12,2) := 0;
  v_total_price numeric(12,2);
  v_pieces integer := 0;
  v_line_count integer := 0;
begin
  -- The buyer identity must come from the authenticated session, never caller input.
  if auth.role() <> 'service_role' and (auth.uid() is null or auth.uid() <> p_buyer_id) then
    raise exception 'Authenticated buyer does not match the session' using errcode = '42501';
  end if;

  -- (a) Shape validation.
  if p_buyer_id is null or p_seller_id is null then
    raise exception 'Buyer and seller are required' using errcode = '22023';
  end if;
  if p_buyer_id = p_seller_id then
    raise exception 'Buyer and seller must be different' using errcode = '23514';
  end if;

  -- Buyer gender drives the per-line audience check below. A missing
  -- gender only fails restricted (men_only/women_only) lines, matching
  -- the products SELECT policy; 'all' lines stay open.
  select pr.gender into v_buyer_gender
    from public.profiles pr
   where pr.id = p_buyer_id;
  if p_items is null or jsonb_typeof(p_items) <> 'array' then
    raise exception 'Items must be a JSON array' using errcode = '22023';
  end if;
  if jsonb_array_length(p_items) < 2 or jsonb_array_length(p_items) > 20 then
    raise exception 'A bundle needs 2 to 20 lines' using errcode = '22023';
  end if;

  -- Deterministic (product, variant) order, so concurrent bundle
  -- creations take product-row locks in the same order (no deadlock).
  -- This is the canonical lock order: the accept trigger and the
  -- restore path lock product rows in this exact order. NULL variant
  -- sorts last (Postgres ASC default, stated explicitly so the three
  -- paths can never drift apart silently).
  select jsonb_agg(elem order by elem ->> 'product_id', elem ->> 'variant_id' nulls last)
    into v_items
    from jsonb_array_elements(p_items) elem;

  -- (a2) Reject duplicate (product_id, variant_id) pairs. NULL
  -- variant_id COUNTS: two lines for the same product without a
  -- variant are the same line, and a plain UNIQUE would not catch
  -- them (Postgres treats NULLs as distinct). The expression unique
  -- index on bundle_order_items is the third layer; this is the
  -- user-facing error. (Lines with a missing product_id are excluded
  -- here — step (d) below rejects them with its own error.)
  if exists (
    select 1
      from jsonb_array_elements(v_items) elem
     where elem ->> 'product_id' is not null
     group by elem ->> 'product_id',
              coalesce(elem ->> 'variant_id', '')
    having count(*) > 1
  ) then
    raise exception 'A product (and variant) can appear only once in a bundle'
      using errcode = '23514';
  end if;

  -- (a3) Aggregate quantities per (product_id, variant_id) BEFORE any
  -- stock check and before the 99-piece total, so the checks always
  -- run on the quantity actually asked for per product. With the
  -- duplicate rejection above this is normally the identity
  -- transform; it is the second layer if a duplicate ever slips
  -- past. The rebuilt array keeps only the keys the rest of the
  -- function reads (product_id, variant_id, quantity); a missing or
  -- empty variant_id normalizes to JSON null.
  select jsonb_agg(
           jsonb_build_object(
             'product_id', product_id,
             'variant_id', variant_id,
             'quantity', total_qty
           )
           order by product_id, variant_id nulls last
         )
    into v_items
    from (
      select elem ->> 'product_id' as product_id,
             nullif(coalesce(elem ->> 'variant_id', ''), '') as variant_id,
             sum(coalesce((elem ->> 'quantity')::integer, 1)) as total_qty
        from jsonb_array_elements(v_items) elem
       group by elem ->> 'product_id',
                nullif(coalesce(elem ->> 'variant_id', ''), '')
    ) agg;

  -- (b) One advisory lock per (buyer, seller): bundles from the same
  -- buyer to the same seller serialize, as the single-order creation
  -- trigger does (its lock key is product:buyer instead).
  perform pg_advisory_xact_lock(
    hashtextextended('bundle:' || p_buyer_id::text || ':' || p_seller_id::text, 0)
  );

  -- (c) No active bundle may exist between these two parties.
  -- 'delivered' counts as active (the single-order duplicate check
  -- uses the same three states); v1 omitted it.
  if exists (select 1 from public.bundle_orders b
              where b.buyer_id = p_buyer_id
                and b.seller_id = p_seller_id
                and b.status in ('pending', 'accepted', 'delivered')) then
    raise exception 'An active bundle order already exists' using errcode = '23514';
  end if;

  -- (d) An active SINGLE order or a pending offer on any line blocks
  -- the bundle (same 409 the single-order flow returns).
  for v_item in select * from jsonb_array_elements(v_items) loop
    if v_item ->> 'product_id' is null
       or (v_item ->> 'product_id')::uuid is null then
      raise exception 'Every bundle line needs a product_id' using errcode = '22023';
    end if;
    if exists (select 1 from public.product_orders o
                where o.product_id = (v_item ->> 'product_id')::uuid
                  and o.buyer_id = p_buyer_id
                  and o.status in ('pending', 'accepted', 'delivered')) then
      raise exception 'A single order is already active for one of the products'
        using errcode = '23514';
    end if;
    if exists (select 1 from public.product_offers o
                where o.product_id = (v_item ->> 'product_id')::uuid
                  and o.buyer_id = p_buyer_id
                  and o.status = 'pending') then
      raise exception 'A pending offer already exists for one of the products'
        using errcode = '23514';
    end if;
  end loop;

  -- (e) Per-line validation + price/quantity snapshot. Prices are
  -- server-derived from products.price only: product_variants has NO
  -- price column (20261127120748), so using the product price is
  -- correct — a variant cannot have its own price.
  for v_item in select * from jsonb_array_elements(v_items) loop
    v_product_id := (v_item ->> 'product_id')::uuid;
    v_variant_id := null;
    if v_item ? 'variant_id' and v_item ->> 'variant_id' is not null
       and v_item ->> 'variant_id' <> '' then
      v_variant_id := (v_item ->> 'variant_id')::uuid;
    end if;
    v_qty := coalesce((v_item ->> 'quantity')::integer, 1);
    if v_qty < 1 or v_qty > 99 then
      raise exception 'Line quantity must be between 1 and 99' using errcode = '22023';
    end if;

    -- The product row lock is taken here (as validate_product_order_
    -- insert does); two accepts racing on the same product serialize.
    select p.price, p.quantity, p.status, p.owner_id, p.audience,
           exists (select 1 from public.product_variants pv
                    where pv.product_id = p.id)
      into v_price, v_product_quantity, v_product_status, v_owner_id,
           v_audience, v_has_variants
      from public.products p
     where p.id = v_product_id
       for update;
    if not found then
      raise exception 'Product not found' using errcode = '23514';
    end if;
    if v_product_status <> 'published' then
      raise exception 'out_of_stock' using errcode = '23514';
    end if;

    -- FIX (2026-12-08): every line must belong to the named seller.
    -- Before this, a bundle could snapshot another seller's products
    -- at the named seller's tier discount and block the buyer/seller
    -- pair with an active bundle the named seller could never accept
    -- (the accept trigger already rejects foreign lines). The product
    -- row is already locked FOR UPDATE above, so owner/audience are
    -- read consistently with the price/stock snapshot.
    if v_owner_id <> p_seller_id then
      raise exception 'All bundle products must belong to the seller'
        using errcode = '23514';
    end if;

    -- FIX (2026-12-08): audience restriction applies to bundle lines,
    -- same rule as products/conversations/messages.
    if not (v_audience = 'all'
            or (v_audience = 'women_only' and v_buyer_gender = 'female')
            or (v_audience = 'men_only' and v_buyer_gender = 'male')) then
      raise exception 'Product is not available for this buyer'
        using errcode = '42501';
    end if;

    if v_variant_id is not null then
      -- Variant-quantity check has no row lock here — by design, as
      -- in the single-order insert trigger: the ACCEPT-time conditional
      -- UPDATE (quantity >= qty) is the authoritative reservation.
      if not exists (select 1 from public.product_variants pv
                      where pv.id = v_variant_id
                        and pv.product_id = v_product_id
                        and pv.quantity >= v_qty) then
        raise exception 'out_of_stock' using errcode = '23514';
      end if;
    else
      if v_has_variants then
        raise exception 'A variant must be selected for this product'
          using errcode = '23514';
      end if;
      -- Non-variant listings can hold several identical units:
      -- the bundle may take up to products.quantity.
      if v_qty > v_product_quantity then
        raise exception 'Requested quantity exceeds available stock'
          using errcode = '23514';
      end if;
    end if;

    v_subtotal := v_subtotal + (v_price * v_qty);
    v_pieces := v_pieces + v_qty;
    v_line_count := v_line_count + 1;
  end loop;

  -- (f) The 99-piece cap is on the SUM, not per line (v1 checked the
  -- per-line quantity only — a 20-line bundle of 99 each would have
  -- passed). Both the table CHECK and this check enforce it.
  if v_pieces > 99 then
    raise exception 'A bundle cannot exceed 99 pieces' using errcode = '22023';
  end if;

  -- (g) Tier: the highest ACTIVE tier whose min_items <= total pieces.
  -- Tier changes affect new bundles only (the values are snapshotted).
  select coalesce(max(discount_percent), 0)
    into v_discount_percent
    from public.seller_bundle_tiers
   where seller_id = p_seller_id
     and is_active
     and min_items <= v_pieces;
  v_discount_amount := round(v_subtotal * v_discount_percent / 100.0, 2);
  v_total_price := v_subtotal - v_discount_amount;

  -- (h) Insert (the delivery-verified insert trigger requires this flag;
  -- the edge function verified the ORS route before calling us).
  perform pg_catalog.set_config('kenza.delivery_verified', 'true', true);

  insert into public.bundle_orders (
    buyer_id, seller_id,
    subtotal, discount_percent, discount_amount, total_price,
    total_pieces,
    delivery_service_area_id, delivery_address,
    delivery_latitude, delivery_longitude, delivery_road_distance_km, delivery_landmark
  ) values (
    p_buyer_id, p_seller_id,
    v_subtotal, v_discount_percent, v_discount_amount, v_total_price,
    v_pieces,
    p_delivery_service_area_id, p_delivery_address,
    p_delivery_latitude, p_delivery_longitude, p_delivery_road_distance_km, nullif(btrim(coalesce(p_delivery_landmark,'')),'')
  ) returning id into v_bundle_id;

  for v_item in select * from jsonb_array_elements(v_items) loop
    v_product_id := (v_item ->> 'product_id')::uuid;
    v_variant_id := null;
    if v_item ? 'variant_id' and v_item ->> 'variant_id' is not null
       and v_item ->> 'variant_id' <> '' then
      v_variant_id := (v_item ->> 'variant_id')::uuid;
    end if;
    v_qty := coalesce((v_item ->> 'quantity')::integer, 1);
    select price into v_price from public.products where id = v_product_id;
    insert into public.bundle_order_items
      (bundle_order_id, product_id, variant_id, quantity, unit_price)
    values (v_bundle_id, v_product_id, v_variant_id, v_qty, v_price);
  end loop;

  return v_bundle_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_delivery_product_order(p_buyer_id uuid, p_product_id uuid, p_variant_id uuid, p_quantity integer, p_service_area_id uuid, p_delivery_address text, p_delivery_landmark text, p_delivery_latitude double precision, p_delivery_longitude double precision, p_delivery_road_distance_km numeric)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_order_id uuid;
begin
 if coalesce(auth.jwt() ->> 'role', '') <> 'service_role'
    and (auth.uid() is null or auth.uid() <> p_buyer_id) then
   raise exception 'Authenticated buyer does not match the session' using errcode = '42501';
 end if;

 if p_buyer_id is null or p_product_id is null or p_service_area_id is null or p_delivery_address is null
 or char_length(btrim(p_delivery_address)) not between 5 and 500 or p_delivery_latitude is null
 or p_delivery_latitude not between -90 and 90 or p_delivery_longitude is null
 or p_delivery_longitude not between -180 and 180 or p_delivery_road_distance_km is null
 or p_delivery_road_distance_km<=0 then raise exception 'Invalid delivery snapshot' using errcode='22023'; end if;
 if not exists(select 1 from public.service_areas a where a.id=p_service_area_id and a.is_active
 and a.center is not null and a.max_road_distance_km is not null and p_delivery_road_distance_km<=a.max_road_distance_km)
 then raise exception 'Delivery area is inactive or route exceeds configured limit' using errcode='23514'; end if;
 perform pg_catalog.set_config('request.jwt.claim.sub',p_buyer_id::text,true);
 perform pg_catalog.set_config('request.jwt.claim.role','authenticated',true);
 perform pg_catalog.set_config('kenza.delivery_verified','true',true);
 insert into public.product_orders(product_id,variant_id,quantity,delivery_service_area_id,delivery_address,delivery_landmark,delivery_latitude,delivery_longitude,delivery_road_distance_km)
 values(p_product_id,p_variant_id,coalesce(p_quantity,1),p_service_area_id,btrim(p_delivery_address),nullif(btrim(p_delivery_landmark),''),p_delivery_latitude,p_delivery_longitude,p_delivery_road_distance_km)
 returning id into v_order_id;
 return v_order_id;
end; $function$;

CREATE OR REPLACE FUNCTION public.create_delivery_product_order_checkout(p_buyer_id uuid, p_product_id uuid, p_variant_id uuid, p_quantity integer, p_service_area_id uuid, p_delivery_address text, p_delivery_landmark text, p_delivery_latitude double precision, p_delivery_longitude double precision, p_delivery_road_distance_km numeric, p_buyer_protection_selected boolean, p_checkout_payment_method text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_order_id uuid; v_price_cents bigint; v_fee_cents bigint; v_shipping_cents bigint:=7000;
begin
  if p_checkout_payment_method not in ('card','wallet','instapay','cash_on_delivery') then
    raise exception 'unsupported_checkout_payment_method' using errcode='22023';
  end if;
  v_order_id:=public.create_delivery_product_order(
    p_buyer_id,p_product_id,p_variant_id,p_quantity,p_service_area_id,
    p_delivery_address,p_delivery_landmark,p_delivery_latitude,
    p_delivery_longitude,p_delivery_road_distance_km
  );
  select round(agreed_price*100)::bigint into v_price_cents
    from public.product_orders where id=v_order_id;
  if v_price_cents is null or v_price_cents<=0 then
    raise exception 'invalid_order_price' using errcode='23514';
  end if;
  v_fee_cents:=case when coalesce(p_buyer_protection_selected,false)
    then (v_price_cents*8+50)/100 else 0 end;
  update public.product_orders
     set fulfillment_method='kenza_shipping',
         checkout_payment_method=p_checkout_payment_method,
         buyer_protection_selected=coalesce(p_buyer_protection_selected,false),
         protection_fee_cents=v_fee_cents,
         shipping_fee_cents=v_shipping_cents,
         checkout_total_cents=v_price_cents+v_fee_cents+v_shipping_cents,
         cash_collection_status=case when p_checkout_payment_method='cash_on_delivery' then 'pending' else 'not_applicable' end,
         protection_status=case when coalesce(p_buyer_protection_selected,false) then 'awaiting_receipt' else 'not_selected' end
   where id=v_order_id;
  return v_order_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_personal_pickup_product_order(p_product_id uuid, p_variant_id uuid DEFAULT NULL::uuid, p_quantity integer DEFAULT 1)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_order_id uuid; v_seller uuid; v_price bigint;
begin
  if auth.uid() is null then raise exception 'Authentication required' using errcode='42501'; end if;
  if p_quantity is null or p_quantity<1 or p_quantity>99 then raise exception 'invalid_quantity' using errcode='22023'; end if;
  select owner_id into v_seller from public.products where id=p_product_id and status='published';
  if not found or v_seller=auth.uid() then raise exception 'Product unavailable' using errcode='23514'; end if;
  -- No seller_pickup_addresses check: pickup is agreed in chat and
  -- requires no seller pickup configuration.
  insert into public.product_orders(
    product_id,variant_id,quantity,fulfillment_method,checkout_payment_method,
    buyer_protection_selected,protection_fee_cents,shipping_fee_cents,
    pickup_address_snapshot,protection_status,cash_collection_status
  ) values (
    p_product_id,p_variant_id,p_quantity,'personal_pickup','offline',
    false,0,0,null,'not_selected','not_applicable'
  ) returning id into v_order_id;
  select round(agreed_price*100)::bigint into v_price from public.product_orders where id=v_order_id;
  update public.product_orders set checkout_total_cents=v_price where id=v_order_id;
  return v_order_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_product_auction(p_product_id uuid, p_starting_price numeric, p_reserve_price numeric DEFAULT NULL::numeric, p_buy_now_price numeric DEFAULT NULL::numeric, p_duration_days integer DEFAULT 3, p_bid_increment numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := (select auth.uid());
  v_product public.products%rowtype;
  a public.product_auctions%rowtype;
begin
  if v_uid is null then
    raise exception 'auction_login_required' using errcode = '42501';
  end if;
  -- Money is cents-exact everywhere in auctions.
  p_starting_price := round(p_starting_price, 2);
  p_reserve_price := round(p_reserve_price, 2);
  p_buy_now_price := round(p_buy_now_price, 2);
  p_bid_increment := round(p_bid_increment, 2);
  if p_duration_days not in (1, 3, 5, 7) then
    raise exception 'auction_invalid_duration' using errcode = '22023';
  end if;
  if p_starting_price is null or p_starting_price <= 0 then
    raise exception 'auction_invalid_starting_price' using errcode = '22023';
  end if;
  if p_reserve_price is not null and p_reserve_price < p_starting_price then
    raise exception 'auction_reserve_below_start' using errcode = '22023';
  end if;
  if p_buy_now_price is not null
     and (p_buy_now_price <= p_starting_price
          or (p_reserve_price is not null
              and p_buy_now_price < p_reserve_price)) then
    raise exception 'auction_invalid_buy_now_price' using errcode = '22023';
  end if;
  if p_bid_increment is not null and p_bid_increment <= 0 then
    raise exception 'auction_invalid_increment' using errcode = '22023';
  end if;
  if not exists (select 1 from public.profiles
                  where id = v_uid and account_status = 'active'
                    and frozen_at is null) then
    raise exception 'auction_account_not_active' using errcode = '42501';
  end if;

  perform public.auction_product_lock(p_product_id);
  select * into v_product from public.products
   where id = p_product_id for update;
  if not found or v_product.owner_id <> v_uid then
    raise exception 'auction_not_your_product' using errcode = '42501';
  end if;
  if v_product.status not in ('published', 'draft')
     or coalesce(v_product.frozen_by_account, false) then
    raise exception 'auction_listing_unavailable' using errcode = '23514';
  end if;
  if v_product.has_variants or v_product.quantity <> 1 then
    raise exception 'auction_single_item_only' using errcode = '23514';
  end if;
  if exists (select 1 from public.product_auctions
              where product_id = p_product_id
                and status in ('pending_review','active')) then
    raise exception 'auction_already_active' using errcode = '23505';
  end if;
  if exists (select 1 from public.product_orders
              where product_id = p_product_id
                and status in ('pending', 'accepted', 'delivered')) then
    raise exception 'auction_product_has_active_order' using errcode = '23514';
  end if;
  if exists (select 1 from public.product_offers
              where product_id = p_product_id
                and status in ('pending', 'accepted')) then
    raise exception 'auction_product_has_active_offer' using errcode = '23514';
  end if;
  if exists (select 1 from public.bundle_order_items bi
              join public.bundle_orders bo on bo.id = bi.bundle_order_id
             where bi.product_id = p_product_id
               and bo.status in ('pending', 'accepted', 'delivered')) then
    raise exception 'auction_product_in_active_bundle' using errcode = '23514';
  end if;

  insert into public.product_auctions (
    product_id, seller_id, starting_price, reserve_price, buy_now_price,
    bid_increment, status, duration_days, starts_at, ends_at
  ) values (
    p_product_id, v_uid, p_starting_price, p_reserve_price, p_buy_now_price,
    p_bid_increment,
    case when coalesce((select admin_review_required
                          from public.auction_settings where id), true)
         then 'pending_review' else 'active' end,
    p_duration_days,
    now(), now() + make_interval(days => p_duration_days)
  ) returning * into a;
  return public.auction_public_json(a);
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_seller_settlement_on_receipt()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if new.status='completed' and new.payment_status='paid'
     and new.fulfillment_method='kenza_shipping'
     and (old.status is distinct from new.status or old.payment_status is distinct from new.payment_status) then
    insert into public.seller_settlements(order_id,seller_id,amount_cents,status,eligible_at)
    values(new.id,new.seller_id,round(new.agreed_price*100)::bigint,
      case when new.buyer_protection_selected then 'on_hold' else 'eligible' end,
      case when new.buyer_protection_selected then null else now() end)
    on conflict(order_id) do nothing;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_user_notification(p_user_id uuid, p_type text, p_title text, p_body text, p_data jsonb, p_event_key text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  insert into public.notifications(user_id, type, title, body, data, event_key)
  values (p_user_id, p_type, p_title, p_body, coalesce(p_data, '{}'::jsonb), p_event_key)
  on conflict (event_key) do nothing;
$function$;

CREATE OR REPLACE FUNCTION public.deactivate_device_token(p_token text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;

  if p_token is null or length(btrim(p_token)) < 20 or length(p_token) > 4096 then
    raise exception 'Invalid device token' using errcode = '22023';
  end if;

  update public.device_tokens
  set is_active = false, updated_at = now()
  where user_id = v_user_id and token = p_token;
end;
$function$;

CREATE OR REPLACE FUNCTION public.dispatch_kenza_push_notification()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'vault', 'net'
AS $function$
declare
  v_apikey text;
begin
  select decrypted_secret into v_apikey
  from vault.decrypted_secrets
  where name = 'kenza_push_webhook_apikey'
  limit 1;

  if v_apikey is null then
    raise exception 'Kenza push webhook credential is not configured in Vault';
  end if;

  perform net.http_post(
    url := 'https://mxdcfewkajwvtwtjoeia.supabase.co/functions/v1/send-push-notification',
    body := jsonb_build_object('type', 'INSERT', 'table', 'notifications', 'schema', 'public', 'record', to_jsonb(NEW), 'old_record', null),
    headers := jsonb_build_object('Content-Type', 'application/json', 'apikey', v_apikey),
    timeout_milliseconds := 10000
  );
  return NEW;
end;
$function$;

CREATE OR REPLACE FUNCTION public.enforce_checkout_fulfillment_payment()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if ((old.status = 'accepted' and new.status = 'delivered')
      or (old.status = 'delivered' and new.status = 'completed'))
     and (new.checkout_payment_method in ('card', 'wallet', 'instapay')
          or new.source_auction_id is not null)
     and new.payment_status is distinct from 'paid' then
    raise exception 'online_payment_required_before_delivery'
      using errcode = '23514';
  end if;

  if old.status = 'delivered' and new.status = 'completed'
     and new.fulfillment_method = 'kenza_shipping'
     and new.checkout_payment_method = 'cash_on_delivery'
     and new.cash_collection_status is distinct from 'collected' then
    raise exception 'cash_collection_required_before_completion'
      using errcode = '23514';
  end if;

  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.enforce_daily_offer_limit()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_count integer;
begin
  select count(*) into v_count
  from public.product_offers
  where buyer_id = new.buyer_id
    and (created_at at time zone 'Africa/Cairo')::date
        = (now() at time zone 'Africa/Cairo')::date;
  if v_count >= 25 then
    raise exception 'daily_offer_limit_reached' using errcode = '23514';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.enforce_message_block()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_other uuid;
begin
  select case when c.buyer_id = new.sender_id then c.seller_id
              else c.buyer_id end
    into v_other
  from public.conversations c
  where c.id = new.conversation_id;
  if v_other is not null and exists (
    select 1 from public.user_blocks b
    where (b.blocker_id = new.sender_id and b.blocked_id = v_other)
       or (b.blocker_id = v_other and b.blocked_id = new.sender_id)
  ) then
    raise exception 'user_blocked' using errcode = '42501';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.enforce_seller_bundle_tier_limit()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_active integer;
begin
  if new.is_active then
    perform pg_advisory_xact_lock(
      hashtextextended('bundle-tier:' || new.seller_id::text, 0)
    );
    select count(*) into v_active
    from public.seller_bundle_tiers
    where seller_id = new.seller_id
      and is_active
      and id is distinct from new.id;
    if v_active >= 5 then
      raise exception 'A seller can have at most 5 active bundle tiers'
        using errcode = '23514';
    end if;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.finalize_auction(p_auction_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  a public.product_auctions%rowtype;
begin
  select * into a from public.product_auctions
   where id = p_auction_id for update;
  if not found then
    raise exception 'auction_not_found' using errcode = 'P0002';
  end if;
  a := public.finalize_auction_row(a);
  return public.auction_public_json(a);
end;
$function$;

CREATE OR REPLACE FUNCTION public.finalize_auction_row(a product_auctions)
 RETURNS product_auctions
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_title text;
  v_recipient uuid;
  v_payable numeric;
  v_updated public.product_auctions%rowtype;
begin
  if a.status = 'ended_won' and a.order_id is null then
    -- Recovery: a previous finalize set the winner but the order
    -- is missing; create it (idempotent) instead of stranding it.
    perform public.create_auction_order(a);
    select * into a from public.product_auctions where id = a.id;
    return a;
  end if;
  if a.status <> 'active' or a.ends_at > now() then
    return a;
  end if;
  select title into v_title from public.products where id = a.product_id;

  if a.current_bidder_id is not null
     and (a.reserve_price is null
          or a.current_max_bid >= a.reserve_price) then
    v_payable := least(a.current_max_bid,
                       greatest(coalesce(a.current_price, a.starting_price),
                                coalesce(a.reserve_price, 0)));
    update public.product_auctions
       set status = 'ended_won', winner_id = a.current_bidder_id,
           winning_price = v_payable, finalized_at = now(),
           finalize_error = null, finalize_failed_at = null,
           updated_at = now()
     where id = a.id and status = 'active'
     returning * into v_updated;
    if v_updated.id is null then
      select * into a from public.product_auctions where id = a.id;
      return a;
    end if;
    a := v_updated;
    perform public.create_auction_order(a);
    select * into a from public.product_auctions where id = a.id;
    perform public.auction_notify(
      a.winner_id, 'auction_won', 'مبروك، كسبت المزاد',
      'كسبت مزاد «' || coalesce(v_title, '') || '» بسعر '
        || a.winning_price::text || ' ج.م. ادفع خلال ٢٤ ساعة من طلباتك.',
      a, 'won');
    perform public.auction_notify(
      a.seller_id, 'auction_sold', 'اتباع في المزاد',
      'انتهى مزاد «' || coalesce(v_title, '') || '» بسعر '
        || a.winning_price::text || ' ج.م، واتعمل طلب للفائز.',
      a, 'sold');
    for v_recipient in
      select distinct bidder_id from public.auction_bids
       where auction_id = a.id and bidder_id <> a.winner_id
    loop
      perform public.auction_notify(
        v_recipient, 'auction_lost', 'انتهى المزاد',
        'انتهى مزاد «' || coalesce(v_title, '')
          || '» وفاز بيه مزايد تاني بسعر ' || a.winning_price::text || ' ج.م.',
        a, 'lost');
    end loop;
  else
    update public.product_auctions
       set status = 'ended_no_sale', finalized_at = now(), updated_at = now(),
           finalize_error = null, finalize_failed_at = null
     where id = a.id and status = 'active'
     returning * into v_updated;
    if v_updated.id is null then
      select * into a from public.product_auctions where id = a.id;
      return a;
    end if;
    a := v_updated;
    perform public.auction_notify(
      a.seller_id, 'auction_no_sale', 'انتهى المزاد من غير بيع',
      case when a.bid_count = 0
        then 'انتهى مزاد «' || coalesce(v_title, '') || '» من غير أي مزايدة.'
        else 'انتهى مزاد «' || coalesce(v_title, '')
             || '» من غير ما يوصل للحد الأدنى السري، فما اتباعش.' end,
      a, 'no_sale');
    for v_recipient in
      select distinct bidder_id from public.auction_bids
       where auction_id = a.id
    loop
      perform public.auction_notify(
        v_recipient, 'auction_lost', 'انتهى المزاد من غير بيع',
        'انتهى مزاد «' || coalesce(v_title, '')
          || '» من غير ما يوصل للحد الأدنى السري، فما اتباعش لحد.',
        a, 'lost');
    end loop;
  end if;

  for v_recipient in
    select w.user_id from public.auction_watches w
     where w.auction_id = a.id
       and w.user_id <> a.seller_id
       and (a.winner_id is null or w.user_id <> a.winner_id)
       and not exists (select 1 from public.auction_bids b
                        where b.auction_id = a.id
                          and b.bidder_id = w.user_id)
  loop
    perform public.auction_notify(
      v_recipient, 'auction_ended', 'انتهى مزاد كنت بتتابعه',
      'انتهى مزاد «' || coalesce(v_title, '') || '».', a, 'ended');
  end loop;
  return a;
end;
$function$;

CREATE OR REPLACE FUNCTION public.finish_ai_usage_attempt(p_service_key text, p_request_id uuid, p_attempt_no integer, p_http_status integer, p_succeeded boolean, p_input_tokens bigint DEFAULT NULL::bigint, p_output_tokens bigint DEFAULT NULL::bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_input_rate numeric;
  v_output_rate numeric;
begin
  if v_user_id is null then
    raise exception 'Authentication required' using errcode='28000';
  end if;
  if p_service_key is null or p_service_key not in ('product_suggestions','image_review','image_search')
     or p_request_id is null or p_attempt_no is null or p_attempt_no < 1 or p_attempt_no > 20 then
    raise exception 'Invalid AI usage finish request' using errcode='22023';
  end if;

  update public.ai_usage_events e
  set finished_at=now(),
      provider_http_status=p_http_status,
      succeeded=p_succeeded,
      input_tokens=case when p_input_tokens is null then null else greatest(0,p_input_tokens) end,
      output_tokens=case when p_output_tokens is null then null else greatest(0,p_output_tokens) end,
      estimated_cost_usd=case
        when p_input_tokens is null or p_output_tokens is null then null
        when ip.scheduled_effective_at is not null and ip.scheduled_effective_at <= now()
          and ip.scheduled_input_cost_per_million_usd is not null
          and ip.scheduled_output_cost_per_million_usd is not null
          then (p_input_tokens::numeric * ip.scheduled_input_cost_per_million_usd
               + p_output_tokens::numeric * ip.scheduled_output_cost_per_million_usd) / 1000000
        when ip.input_cost_per_million_usd is null or ip.output_cost_per_million_usd is null then null
        else (p_input_tokens::numeric * ip.input_cost_per_million_usd
             + p_output_tokens::numeric * ip.output_cost_per_million_usd) / 1000000
      end
  from public.ai_model_pricing ip
  where e.user_id=v_user_id and e.service_key=p_service_key
    and e.request_id=p_request_id and e.attempt_no=p_attempt_no
    and ip.model=e.model;
  return found;
end;
$function$;

CREATE OR REPLACE FUNCTION public.finish_ai_usage_attempt_for_user(p_user_id uuid, p_service_key text, p_request_id uuid, p_attempt_no integer, p_http_status integer, p_succeeded boolean, p_input_tokens bigint DEFAULT NULL::bigint, p_output_tokens bigint DEFAULT NULL::bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  if p_user_id is null then
    raise exception 'User required' using errcode = '28000';
  end if;
  if p_service_key is null or p_service_key not in ('product_suggestions', 'image_review', 'image_search')
     or p_request_id is null or p_attempt_no is null or p_attempt_no < 1 or p_attempt_no > 20 then
    raise exception 'Invalid AI usage finish request' using errcode = '22023';
  end if;

  update public.ai_usage_events e
  set finished_at = now(),
      provider_http_status = p_http_status,
      succeeded = p_succeeded,
      input_tokens = case when p_input_tokens is null then null
                          else greatest(0, p_input_tokens) end,
      output_tokens = case when p_output_tokens is null then null
                           else greatest(0, p_output_tokens) end,
      estimated_cost_usd = case
        when p_input_tokens is null or p_output_tokens is null then null
        when ip.scheduled_effective_at is not null and ip.scheduled_effective_at <= now()
          and ip.scheduled_input_cost_per_million_usd is not null
          and ip.scheduled_output_cost_per_million_usd is not null
          then (p_input_tokens::numeric * ip.scheduled_input_cost_per_million_usd
               + p_output_tokens::numeric * ip.scheduled_output_cost_per_million_usd) / 1000000
        when ip.input_cost_per_million_usd is null or ip.output_cost_per_million_usd is null then null
        else (p_input_tokens::numeric * ip.input_cost_per_million_usd
             + p_output_tokens::numeric * ip.output_cost_per_million_usd) / 1000000
      end
  from public.ai_model_pricing ip
  where e.user_id = p_user_id and e.service_key = p_service_key
    and e.request_id = p_request_id and e.attempt_no = p_attempt_no
    and ip.model = e.model;
  return found;
end;
$function$;

CREATE OR REPLACE FUNCTION public.finish_push_notification_delivery(p_notification_id uuid, p_device_token_id uuid, p_success boolean, p_error text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
begin
  update public.push_notification_deliveries
  set status = case when p_success then 'sent' else 'failed' end,
      sent_at = case when p_success then now() else null end,
      last_error = case when p_success then null else left(coalesce(p_error, 'Unknown FCM error'), 500) end
  where notification_id = p_notification_id
    and device_token_id = p_device_token_id
    and status = 'processing';
end;
$function$;

CREATE OR REPLACE FUNCTION public.freeze_my_account()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  update public.profiles
     set account_status = 'frozen', frozen_at = now()
   where id = v_user and account_status = 'active';
  if not found then raise exception 'Account cannot be frozen'; end if;
  update public.products
     set status = 'archived', frozen_by_account = true
   where owner_id = v_user and status = 'published';
  update public.device_tokens
     set is_active = false, updated_at = now()
   where user_id = v_user;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_auction_bids(p_auction_id uuid, p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  a public.product_auctions%rowtype;
  v_result jsonb;
begin
  select * into a from public.product_auctions where id = p_auction_id;
  if not found or not public.auction_viewer_allowed(a.product_id) then
    return '[]'::jsonb;
  end if;
  if a.status in ('pending_review', 'rejected')
     and (select auth.uid()) is distinct from a.seller_id
     and not public.is_kenza_admin() then
    return '[]'::jsonb;
  end if;
  select coalesce(jsonb_agg(row_to_json(t)::jsonb order by t.created_at desc),
                  '[]'::jsonb)
    into v_result
    from (
      select b.amount, b.created_at,
             b.bidder_id = (select auth.uid()) as is_mine
        from public.auction_bids b
       where b.auction_id = p_auction_id
       order by b.created_at desc
       limit least(greatest(coalesce(p_limit, 50), 1), 100)
    ) t;
  return v_result;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_delivery_route_input(p_product_id uuid)
 RETURNS TABLE(pickup_latitude double precision, pickup_longitude double precision, max_road_distance_km numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT
    extensions.st_y(pp.location)::double precision,
    extensions.st_x(pp.location)::double precision,
    sa.max_road_distance_km
  FROM public.products AS p
  JOIN public.product_pickup_points AS pp ON pp.product_id = p.id
  JOIN public.service_areas AS sa ON sa.id = p.service_area_id
  WHERE p.id = p_product_id
    AND p.status = 'published'
    AND sa.is_active = true
    AND sa.max_road_distance_km IS NOT NULL;
$function$;

CREATE OR REPLACE FUNCTION public.get_favorite_count(p_product_id uuid)
 RETURNS bigint
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select count(*)
  from public.favorites f
  join public.products p on p.id = f.product_id
  where f.product_id = p_product_id
    and p.status = 'published';
$function$;

CREATE OR REPLACE FUNCTION public.get_favorite_counts(p_product_ids uuid[])
 RETURNS TABLE(product_id uuid, favorite_count bigint)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select p.id, count(f.id)
  from public.products p
  left join public.favorites f on f.product_id = p.id
  where p.id = any (p_product_ids)
    and p.status = 'published'
  group by p.id;
$function$;

CREATE OR REPLACE FUNCTION public.get_my_auctions(p_section text DEFAULT 'all'::text, p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null then
    raise exception 'auction_login_required' using errcode = '42501';
  end if;
  if p_section not in ('watching','bidding','won','selling','ended',
                       'history','all') then
    raise exception 'auction_invalid_section' using errcode = '22023';
  end if;
  return coalesce((select jsonb_agg(row_data order by sort_group asc, sort_at asc nulls last, ended_at desc)
    from (
      select
        case when a.status in ('pending_review','active') then 0 else 1 end
          as sort_group,
        case when a.status in ('pending_review','active') then a.ends_at
             end as sort_at,
        public.auction_public_json(a) || jsonb_build_object(
          'product_title', p.title,
          'product_condition', p.condition,
          'product_audience', p.audience,
          'product_category_id', p.category_id,
          'product_image_path', (
            select pi.storage_path from public.product_images pi
             where pi.product_id = p.id
             order by pi.sort_order asc, pi.created_at asc limit 1),
          'is_bidding', exists (
            select 1 from public.auction_bids b
             where b.auction_id = a.id and b.bidder_id = v_uid),
          'my_last_bid_at', (
            select max(b.created_at) from public.auction_bids b
             where b.auction_id = a.id and b.bidder_id = v_uid),
          'watched_at', (
            select w.created_at from public.auction_watches w
             where w.auction_id = a.id and w.user_id = v_uid),
          'finalized_at', a.finalized_at,
          'created_at', a.created_at
        ) as row_data,
        coalesce(a.finalized_at, a.created_at) as ended_at
      from public.product_auctions a
      join public.products p on p.id = a.product_id
     where (
         (p_section in ('watching','all') and exists (
            select 1 from public.auction_watches w
             where w.auction_id = a.id and w.user_id = v_uid)
          and a.status = 'active')
         or (p_section in ('bidding','all') and exists (
            select 1 from public.auction_bids b
             where b.auction_id = a.id and b.bidder_id = v_uid)
          and a.status = 'active')
         or (p_section in ('won','all') and a.winner_id = v_uid
             and a.status = 'ended_won')
         or (p_section in ('selling','all') and a.seller_id = v_uid
             and a.status in ('pending_review','active','ended_won'))
         or (p_section in ('ended','history','all')
             and a.status in ('ended_won','ended_no_sale','ended_unpaid',
                              'cancelled','rejected')
             and (a.seller_id = v_uid or a.winner_id = v_uid
                  or exists (select 1 from public.auction_bids b
                              where b.auction_id = a.id
                                and b.bidder_id = v_uid)
                  or exists (select 1 from public.auction_watches w
                              where w.auction_id = a.id
                                and w.user_id = v_uid)))
       )
       -- A pending/rejected auction is its seller's business only.
       and (a.status not in ('pending_review','rejected')
            or a.seller_id = v_uid)
     order by sort_group asc,
              case when a.status in ('pending_review','active')
                   then a.ends_at end asc nulls last,
              coalesce(a.finalized_at, a.created_at) desc
     limit least(greatest(coalesce(p_limit, 50), 1), 100)
    ) rows), '[]'::jsonb);
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_product_auction(p_product_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  a public.product_auctions%rowtype;
begin
  if not public.auction_viewer_allowed(p_product_id) then
    return null;
  end if;
  select * into a from public.product_auctions
   where product_id = p_product_id
   order by (status in ('pending_review','active')) desc, created_at desc
   limit 1;
  if not found then
    return null;
  end if;
  if a.status = 'pending_review'
     and (select auth.uid()) is distinct from a.seller_id
     and not public.is_kenza_admin() then
    return jsonb_build_object('id', a.id, 'product_id', a.product_id,
                              'status', 'pending_review', 'locked', true);
  end if;
  if a.status = 'rejected'
     and (select auth.uid()) is distinct from a.seller_id
     and not public.is_kenza_admin() then
    return null;
  end if;
  return public.auction_public_json(a);
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_product_pickup_point(p_product_id uuid)
 RETURNS TABLE(latitude double precision, longitude double precision)
 LANGUAGE sql
 SET search_path TO ''
AS $function$
  SELECT
    extensions.st_y(pp.location)::double precision,
    extensions.st_x(pp.location)::double precision
  FROM public.product_pickup_points pp
  WHERE pp.product_id = p_product_id
    AND EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.id = pp.product_id AND p.owner_id = (SELECT auth.uid())
    );
$function$;

CREATE OR REPLACE FUNCTION public.get_seller_auction_stats()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := (select auth.uid());
  v_result jsonb;
begin
  if v_uid is null then
    raise exception 'auction_login_required' using errcode = '42501';
  end if;
  select jsonb_build_object(
    'total_auctions', count(*),
    'pending_review', count(*) filter (where a.status = 'pending_review'),
    'active', count(*) filter (where a.status = 'active'),
    'ending_soon_24h', count(*) filter (
      where a.status = 'active' and a.ends_at > now()
        and a.ends_at <= now() + interval '24 hours'),
    'ended_won', count(*) filter (where a.status = 'ended_won'),
    'ended_no_sale', count(*) filter (where a.status = 'ended_no_sale'),
    'ended_unpaid', count(*) filter (where a.status = 'ended_unpaid'),
    'rejected', count(*) filter (where a.status = 'rejected'),
    'cancelled', count(*) filter (where a.status = 'cancelled'),
    'total_bids', coalesce(sum(a.bid_count), 0),
    'active_bids', coalesce(sum(a.bid_count)
                             filter (where a.status = 'active'), 0),
    'watchers', (select count(*) from public.auction_watches w
                  join public.product_auctions pa on pa.id = w.auction_id
                 where pa.seller_id = v_uid),
    'gross_winning_value', coalesce(sum(a.winning_price)
                             filter (where a.status = 'ended_won'), 0),
    'paid_value', coalesce(sum(a.winning_price) filter (
      where a.status = 'ended_won' and exists (
        select 1 from public.product_orders o
         where o.id = a.order_id and o.payment_status = 'paid')), 0),
    'awaiting_payment', count(*) filter (
      where a.status = 'ended_won' and exists (
        select 1 from public.product_orders o
         where o.id = a.order_id and o.payment_status = 'unpaid'
           and o.status = 'accepted')),
    'sell_through_rate', case
      when count(*) filter (where a.status in
             ('ended_won','ended_no_sale','ended_unpaid')) = 0 then null
      else round(count(*) filter (where a.status = 'ended_won')::numeric
                 / count(*) filter (where a.status in
                     ('ended_won','ended_no_sale','ended_unpaid')), 4)
      end
  ) into v_result
  from public.product_auctions a
  where a.seller_id = v_uid;
  return v_result;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_seller_follower_count(p_seller_id uuid)
 RETURNS integer
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select count(*)::integer from public.seller_follows
   where seller_id = p_seller_id;
$function$;

CREATE OR REPLACE FUNCTION public.get_seller_sold_count(p_seller_id uuid)
 RETURNS bigint
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select count(*)
  from public.product_orders
  where seller_id = p_seller_id
    and status in ('delivered', 'completed');
$function$;

CREATE OR REPLACE FUNCTION public.get_service_area_route_input(p_service_area_id uuid)
 RETURNS TABLE(center_latitude double precision, center_longitude double precision, max_road_distance_km numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT extensions.ST_Y(sa.center)::double precision, extensions.ST_X(sa.center)::double precision, sa.max_road_distance_km
 FROM public.service_areas sa
 WHERE sa.id=p_service_area_id AND sa.is_active=true AND sa.center IS NOT NULL AND sa.max_road_distance_km IS NOT NULL;
$function$;

CREATE OR REPLACE FUNCTION public.grant_kenza_admin(p_user_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  if auth.uid() is null or not public.is_kenza_super_admin() then
    raise exception 'Super-admin access required';
  end if;
  if not exists (select 1 from auth.users where id=p_user_id) then
    raise exception 'User not found';
  end if;
  insert into public.admin_accounts(user_id, is_active, is_super_admin, granted_by)
  values (p_user_id, true, false, auth.uid())
  on conflict (user_id) do update
    set is_active=true, is_super_admin=false, granted_by=auth.uid(), granted_at=now();
end;
$function$;

CREATE OR REPLACE FUNCTION public.grant_marketing_consent(p_policy_version text, p_app_version text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_user uuid := auth.uid();
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if exists (select 1 from public.user_consents
             where user_id = v_user and consent_type = 'marketing'
               and withdrawn_at is null) then
    return;
  end if;
  insert into public.user_consents(user_id,consent_type,policy_version,app_version,screen_name)
  values(v_user,'marketing',p_policy_version,p_app_version,'data_protection_settings');
end;
$function$;

CREATE OR REPLACE FUNCTION public.guard_auction_listing_bundle_item_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform public.auction_product_lock(new.product_id);
  if exists (select 1 from public.product_auctions
              where product_id = new.product_id
                and status in ('pending_review', 'active')) then
    raise exception 'auction_listing_use_bidding' using errcode = '23514';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.guard_auction_listing_image_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_product_id uuid := coalesce(new.product_id, old.product_id);
begin
  if exists (select 1 from public.product_auctions
              where product_id = v_product_id
                and status in ('pending_review', 'active'))
     and (tg_op <> 'UPDATE'
          or new.product_id is distinct from old.product_id
          or new.storage_path is distinct from old.storage_path
          or new.alt_text is distinct from old.alt_text) then
    raise exception 'auction_listing_locked' using errcode = '23514';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.guard_auction_listing_offer_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform public.auction_product_lock(new.product_id);
  if exists (select 1 from public.product_auctions
              where product_id = new.product_id
                and status in ('pending_review', 'active')) then
    raise exception 'auction_listing_use_bidding' using errcode = '23514';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.guard_auction_listing_product_delete()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if exists (select 1 from public.product_auctions
              where product_id = old.id
                and status in ('pending_review', 'active')) then
    raise exception 'auction_listing_locked' using errcode = '23514';
  end if;
  return old;
end;
$function$;

CREATE OR REPLACE FUNCTION public.guard_auction_listing_product_update()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if exists (select 1 from public.product_auctions
              where product_id = old.id
                and status in ('pending_review', 'active'))
     and (new.owner_id is distinct from old.owner_id
          or new.title is distinct from old.title
          or new.description is distinct from old.description
          or new.category_id is distinct from old.category_id
          or new.custom_category_name is distinct from old.custom_category_name
          or new.condition is distinct from old.condition
          or new.location is distinct from old.location
          or new.service_area_id is distinct from old.service_area_id
          or new.price is distinct from old.price
          or new.currency is distinct from old.currency
          or new.quantity is distinct from old.quantity
          or new.audience is distinct from old.audience
          or new.has_variants is distinct from old.has_variants
          or new.size is distinct from old.size
          or new.brand is distinct from old.brand
          or new.material is distinct from old.material
          or new.defects is distinct from old.defects
          or (new.status is distinct from old.status
              and not (old.status = 'draft'
                       and new.status = 'published'))) then
    raise exception 'auction_listing_locked' using errcode = '23514';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.guard_auction_listing_variant_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_product_id uuid := coalesce(new.product_id, old.product_id);
begin
  if exists (select 1 from public.product_auctions
              where product_id = v_product_id
                and status in ('pending_review', 'active')) then
    raise exception 'auction_listing_locked' using errcode = '23514';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.guard_auction_single_item()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_product public.products%rowtype;
begin
  select * into v_product from public.products where id = new.product_id;
  if not found then
    raise exception 'auction_product_not_found' using errcode = '23503';
  end if;
  if v_product.has_variants or v_product.quantity <> 1 then
    raise exception 'auction_single_item_only' using errcode = '23514';
  end if;
  if exists (
    select 1 from public.account_roles
    where user_id = new.seller_id
      and role = 'pro_seller'
      and is_active
  ) then
    raise exception 'auction_single_item_only' using errcode = '23514';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.guard_bundle_reserved_variant_quantity()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  -- Internal reservation/restoration updates originate from order status
  -- triggers (trigger depth > 1). Direct seller edits are blocked while
  -- any accepted bundle still reserves this variant.
  if new.quantity is distinct from old.quantity
     and pg_trigger_depth() = 1
     and exists (
       select 1
         from public.bundle_order_items bi
         join public.bundle_orders bo on bo.id = bi.bundle_order_id
        where bi.variant_id = old.id
          and bo.status = 'accepted'
     ) then
    raise exception 'Variant stock cannot be edited while an accepted bundle reserves it'
      using errcode = '23514';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.guard_pickup_address_snapshot()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_pickup jsonb;
begin
  if new.fulfillment_method is distinct from 'personal_pickup' then
    new.pickup_address_snapshot := null;
    return new;
  end if;

  if new.status in ('pending','rejected','cancelled','expired') then
    new.pickup_address_snapshot := null;
    return new;
  end if;

  -- accepted / delivered / completed
  if old.status = 'pending' and new.status = 'accepted' then
    select jsonb_build_object(
      'address',address,'landmark',landmark,'contact_phone',contact_phone,
      'pickup_instructions',pickup_instructions,'latitude',latitude,'longitude',longitude
    ) into v_pickup
    from public.seller_pickup_addresses
    where user_id = new.seller_id;
    -- v_pickup is NULL when the seller configured no pickup address:
    -- that is fine, pickup is agreed in chat. Never raise here.
    new.pickup_address_snapshot := v_pickup;
  else
    -- Preserve the snapshot taken at acceptance; ignore tampering.
    -- Heal legacy accepted rows that have none if an address exists.
    new.pickup_address_snapshot := old.pickup_address_snapshot;
    if new.pickup_address_snapshot is null then
      select jsonb_build_object(
        'address',address,'landmark',landmark,'contact_phone',contact_phone,
        'pickup_instructions',pickup_instructions,'latitude',latitude,'longitude',longitude
      ) into v_pickup
      from public.seller_pickup_addresses
      where user_id = new.seller_id;
      new.pickup_address_snapshot := v_pickup;
    end if;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.guard_product_publication_with_moderation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  moderation_approved boolean := false;
  listing_content_changed boolean := false;
begin
  if tg_op = 'UPDATE' then
    listing_content_changed :=
      new.title is distinct from old.title
      or new.description is distinct from old.description
      or new.category_id is distinct from old.category_id
      or new.price is distinct from old.price
      or new.currency is distinct from old.currency
      or new.audience is distinct from old.audience
      or new.custom_category_name is distinct from old.custom_category_name
      or new.has_variants is distinct from old.has_variants;

    if old.reserved_by_order_id is not null
       and new.reserved_by_order_id is not null
       and (listing_content_changed or new.status is distinct from old.status) then
      raise exception 'This listing is reserved by an accepted order and cannot be edited until the reservation ends'
        using errcode = '23514';
    end if;

    if listing_content_changed then
      if old.status = 'published' then
        new.status := 'draft';
      end if;
      insert into public.product_moderation (
        product_id, owner_id, status, result, reviewed_at, updated_at
      )
      values (new.id, new.owner_id, 'pending', null, null, now())
      on conflict (product_id) do update
        set owner_id = excluded.owner_id,
            status = 'pending',
            result = null,
            reviewed_at = null,
            updated_at = now();
    end if;

    if new.status = 'published'
       and old.status = 'archived'
       and old.reserved_by_order_id is not null
       and new.reserved_by_order_id is null then
      return new;
    end if;
  end if;

  if new.status = 'published' then
    select exists (
      select 1 from public.product_moderation pm
      where pm.product_id = new.id and pm.status = 'approved'
    ) into moderation_approved;
    if not moderation_approved then
      raise exception 'Product images must pass server-side moderation before publication'
        using errcode = '42501';
    end if;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.guard_product_variant_mode()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if new.has_variants then
    if not exists (
      select 1 from public.account_roles r
      where r.user_id=new.owner_id and r.role='pro_seller' and r.is_active
    ) then
      raise exception 'Only active Pro Sellers can manage product variants' using errcode='42501';
    end if;
  end if;

  if tg_op='UPDATE' and new.has_variants is distinct from old.has_variants
     and exists (select 1 from public.product_orders o where o.product_id=old.id) then
    raise exception 'Cannot change single-unit/variant mode while order history exists'
      using errcode='23514';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.guard_profile_gender_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if tg_op = 'UPDATE'
     and old.gender is not null
     and new.gender is distinct from old.gender
     and coalesce((auth.jwt() -> 'app_metadata' ->> 'role') = 'admin', false) = false then
    raise exception 'تغيير النوع يتطلب موافقة الإدارة'
      using errcode = '42501';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.guard_reserved_product_metadata()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_valid_reservation_release boolean := false;
begin
  if old.reserved_by_order_id is not null then
    select
      (
        exists (
          select 1 from public.product_orders o
          where o.id = old.reserved_by_order_id
            and o.product_id = old.id
            and o.seller_id = old.owner_id
            and o.status = 'accepted'
        )
        or exists (
          select 1
          from public.bundle_orders bo
          join public.bundle_order_items bi on bi.bundle_order_id = bo.id
          where bo.id = old.reserved_by_order_id
            and bi.product_id = old.id
            and bo.seller_id = old.owner_id
            and bo.status = 'accepted'
            and bi.variant_id is null
        )
      )
      and new.reserved_by_order_id is null
      and new.status = 'published'
      and new.quantity > old.quantity
      and new.condition is not distinct from old.condition
      and new.location is not distinct from old.location
    into v_valid_reservation_release;

    if (
      new.reserved_by_order_id is distinct from old.reserved_by_order_id
      or new.condition is distinct from old.condition
      or new.location is distinct from old.location
      or new.quantity is distinct from old.quantity
    ) and not v_valid_reservation_release then
      raise exception 'This listing is reserved by an accepted order and cannot be edited until the reservation ends'
        using errcode = '23514';
    end if;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_policy text := coalesce(nullif(new.raw_user_meta_data ->> 'privacy_policy_version',''), '2026-12-08');
  v_app text := coalesce(nullif(new.raw_user_meta_data ->> 'app_version',''), 'unknown');
  v_privacy boolean := coalesce(new.raw_user_meta_data ->> 'privacy_consent','') = 'true';
  v_adult boolean := coalesce(new.raw_user_meta_data ->> 'adult_confirmed','') = 'true';
  v_marketing boolean := coalesce(new.raw_user_meta_data ->> 'marketing_consent','') = 'true';
  v_gender text := nullif(pg_catalog.btrim(new.raw_user_meta_data ->> 'gender'), '');
  v_provider text := coalesce(new.raw_app_meta_data ->> 'provider', 'email');
begin
  -- Email signup carries the consent/age declarations in metadata and they
  -- are mandatory. OAuth (Google/Apple) users never saw the signup screen,
  -- so their profile is created without declarations; the app must collect
  -- privacy consent + age confirmation after first OAuth sign-in before
  -- this migration is relied on for those accounts (owner decision pending).
  if v_provider = 'email' and (not v_privacy or not v_adult) then
    raise exception 'Required signup declarations are missing';
  end if;

  if v_gender is not null and v_gender not in ('male','female') then
    raise exception 'Invalid member gender';
  end if;

  insert into public.profiles(id,display_name,avatar_url,gender,adult_confirmed)
  values (
    new.id,
    nullif(pg_catalog.btrim(new.raw_user_meta_data ->> 'display_name'),''),
    nullif(pg_catalog.btrim(new.raw_user_meta_data ->> 'avatar_url'),''),
    v_gender,
    v_adult
  ) on conflict (id) do update
    set adult_confirmed = excluded.adult_confirmed,
        gender = coalesce(excluded.gender, public.profiles.gender);

  if v_privacy then
    insert into public.user_consents(user_id,consent_type,policy_version,app_version,screen_name)
    values(new.id,'privacy',v_policy,v_app,'signup');
  end if;
  if v_marketing then
    insert into public.user_consents(user_id,consent_type,policy_version,app_version,screen_name)
    values(new.id,'marketing',v_policy,v_app,'signup');
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.hold_settlement_for_protection_claim()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  update public.product_orders set protection_status='disputed',updated_at=now()
   where id=new.order_id and buyer_protection_selected=true and protection_status='active';
  update public.seller_settlements set status='on_hold',updated_at=now()
   where order_id=new.order_id and status in ('on_hold','eligible','processing');
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.increment_product_view(p_product_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  update public.products
     set view_count = view_count + 1
   where id = p_product_id
     and status = 'published'
     and owner_id is distinct from (select auth.uid());
end;
$function$;

CREATE OR REPLACE FUNCTION public.is_active_member_profile(p_user_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.profiles p
    where p.id = p_user_id and p.account_status = 'active'
  );
$function$;

CREATE OR REPLACE FUNCTION public.is_kenza_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select exists (
    select 1 from public.admin_accounts a
    where a.user_id = (select auth.uid())
      and a.is_active = true
  );
$function$;

CREATE OR REPLACE FUNCTION public.is_kenza_super_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select exists (
    select 1 from public.admin_accounts a
    where a.user_id = (select auth.uid())
      and a.is_active = true
      and a.is_super_admin = true
  );
$function$;

CREATE OR REPLACE FUNCTION public.kenza_assign_store_slug()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
declare
  v_base text;
  v_slug text;
  v_n int := 1;
begin
  if new.slug is not null and btrim(new.slug) <> '' then
    new.slug := lower(btrim(new.slug));
    return new;
  end if;
  v_base := coalesce(nullif(public.kenza_slugify(new.store_name), ''),
                     'store-' || substr(md5(new.id::text), 1, 6));
  if length(v_base) < 3 then v_base := v_base || '-store'; end if;
  v_slug := v_base;
  while exists (select 1 from public.stores where slug = v_slug and id <> new.id) loop
    v_n := v_n + 1;
    v_slug := left(v_base, 27) || '-' || v_n;
  end loop;
  new.slug := v_slug;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.kenza_slugify(p_name text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select nullif(trim(both '-' from left(
    regexp_replace(lower(coalesce(p_name,'')), '[^a-z0-9]+', '-', 'g'), 30)), '')
$function$;

CREATE OR REPLACE FUNCTION public.list_active_auctions(p_search text DEFAULT NULL::text, p_category_ids uuid[] DEFAULT NULL::uuid[], p_ending_soon boolean DEFAULT false, p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(jsonb_agg(row_data order by ends_at asc), '[]'::jsonb)
    from (
      select a.ends_at,
             public.auction_public_json(a) || jsonb_build_object(
               'product_title', p.title,
               'product_condition', p.condition,
               'product_audience', p.audience,
               'product_category_id', p.category_id,
               'product_image_path', (
                 select pi.storage_path
                   from public.product_images pi
                  where pi.product_id = p.id
                  order by pi.sort_order asc, pi.created_at asc
                  limit 1
               )
             ) as row_data
        from public.product_auctions a
        join public.products p on p.id = a.product_id
       where a.status = 'active'
         and a.ends_at > now()
         and p.status = 'published'
         and public.auction_viewer_allowed(p.id)
         and (
           p_search is null
           or btrim(p_search) = ''
           or p.title ilike '%' || btrim(p_search) || '%'
         )
         and (
           p_category_ids is null
           or cardinality(p_category_ids) = 0
           or p.category_id = any (p_category_ids)
         )
         and (
           not coalesce(p_ending_soon, false)
           or a.ends_at <= now() + interval '24 hours'
         )
       order by a.ends_at asc
       limit least(greatest(coalesce(p_limit, 50), 1), 100)
    ) rows;
$function$;

CREATE OR REPLACE FUNCTION public.log_admin_action(p_action text, p_target_type text, p_target_id text, p_reason text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  insert into public.admin_actions (admin_id, action, target_type, target_id, reason)
  values ((select auth.uid()), p_action, p_target_type, p_target_id,
          nullif(trim(coalesce(p_reason, '')), ''));
$function$;

CREATE OR REPLACE FUNCTION public.log_admin_user_data_access(p_subject_user_id uuid, p_action text, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_admin uuid := auth.uid();
begin
  if v_admin is null or not public.is_kenza_admin() then
    raise exception 'Admin access required';
  end if;
  if p_action not in ('view','export') then raise exception 'Invalid action'; end if;
  if p_reason is null or char_length(btrim(p_reason)) not between 3 and 500 then
    raise exception 'A reason between 3 and 500 characters is required';
  end if;
  insert into public.admin_user_data_access_log(admin_user_id,subject_user_id,action,reason)
  values(v_admin,p_subject_user_id,p_action,btrim(p_reason));
end;
$function$;

CREATE OR REPLACE FUNCTION public.nearest_product_ids(p_latitude double precision, p_longitude double precision, p_limit integer DEFAULT 20, p_offset integer DEFAULT 0)
 RETURNS TABLE(product_id uuid)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select p.id
  from public.products p
  left join public.seller_pickup_addresses a on a.user_id = p.owner_id
  where p.status = 'published'
  order by
    case when a.latitude is null or a.longitude is null then 1 else 0 end,
    (a.latitude - p_latitude) ^ 2 + (a.longitude - p_longitude) ^ 2,
    p.created_at desc
  limit greatest(1, least(p_limit, 100))
  offset greatest(0, p_offset);
$function$;

CREATE OR REPLACE FUNCTION public.notify_followers_new_product()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if old.status = 'draft' and new.status = 'published' then
    insert into public.notifications (user_id, type, title, body, data, event_key)
    select f.follower_id,
           'new_product_from_seller',
           'منتج جديد من بائع بتتابعه',
           'نزل إعلان جديد: «' || new.title || '»',
           jsonb_build_object('product_id', new.id, 'seller_id', new.owner_id),
           'product:' || new.id::text || ':follower:' || f.follower_id::text
      from public.seller_follows f
     where f.seller_id = new.owner_id
    on conflict (event_key) do nothing;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.notify_new_message()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_recipient uuid;
  v_product_id uuid;
begin
  select case when c.buyer_id = new.sender_id then c.seller_id else c.buyer_id end,
         c.product_id
    into v_recipient, v_product_id
  from public.conversations c
  where c.id = new.conversation_id
    and (c.buyer_id = new.sender_id or c.seller_id = new.sender_id);

  if v_recipient is not null then
    perform public.create_user_notification(
      v_recipient, 'new_message', 'رسالة جديدة',
      'لديك رسالة جديدة بخصوص أحد المنتجات',
      jsonb_build_object('conversation_id', new.conversation_id, 'product_id', v_product_id),
      'message:' || new.id::text
    );
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.notify_offer_activity()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_type text;
  v_title text;
  v_body text;
  v_recipient uuid;
BEGIN
  IF TG_OP = 'INSERT' THEN
    v_type := 'new_offer';
    v_title := 'عرض سعر جديد';
    v_body := 'وصلك عرض سعر جديد على أحد منتجاتك';
    v_recipient := NEW.seller_id;
  ELSIF NEW.status IS DISTINCT FROM OLD.status THEN
    IF NEW.status = 'accepted' THEN
      v_type := 'offer_accepted';
      IF auth.uid() = NEW.buyer_id AND NEW.counter_price IS NOT NULL THEN
        v_title := 'تم قبول العرض المضاد';
        v_body := 'وافق المشتري على العرض المضاد الذي قدمته';
        v_recipient := NEW.seller_id;
      ELSE
        v_title := 'تم قبول العرض';
        v_body := 'تم قبول عرض السعر الذي قدمته';
        v_recipient := NEW.buyer_id;
      END IF;
    ELSIF NEW.status = 'rejected' THEN
      v_type := 'offer_rejected';
      v_title := 'تم رفض العرض';
      v_body := 'لم يتم قبول عرض سعر المنتج';
      v_recipient := NEW.buyer_id;
    ELSE
      RETURN NEW;
    END IF;
  ELSE
    RETURN NEW;
  END IF;

  PERFORM public.create_user_notification(
    v_recipient,
    v_type,
    v_title,
    v_body,
    jsonb_build_object('offer_id', NEW.id, 'product_id', NEW.product_id),
    'offer:' || NEW.id::text || ':' || COALESCE(NEW.status, 'created') || ':' || TG_OP
  );
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.notify_order_activity()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if TG_OP='INSERT' then
    perform public.create_user_notification(NEW.seller_id,'new_order','طلب شراء جديد','لديك طلب شراء جديد لأحد منتجاتك',
      jsonb_build_object('order_id',NEW.id,'product_id',NEW.product_id),'order:'||NEW.id::text||':created');
  elsif NEW.status is distinct from OLD.status then
    if NEW.status='accepted' then
      perform public.create_user_notification(NEW.buyer_id,'order_accepted','تم قبول طلب الشراء','وافق البائع على طلب الشراء. تم حجز المنتج لمدة 24 ساعة.',
        jsonb_build_object('order_id',NEW.id,'product_id',NEW.product_id,'hold_expires_at',NEW.hold_expires_at),'order:'||NEW.id::text||':accepted');
    elsif NEW.status='rejected' then
      perform public.create_user_notification(NEW.buyer_id,'order_rejected','تم رفض طلب الشراء','لم يوافق البائع على طلب الشراء',
        jsonb_build_object('order_id',NEW.id,'product_id',NEW.product_id),'order:'||NEW.id::text||':rejected');
    elsif NEW.status='expired' then
      if OLD.status='accepted' then
        perform public.create_user_notification(NEW.buyer_id,'order_expired','انتهت مهلة حجز المنتج','انتهت مهلة الحجز البالغة 24 ساعة وتم إتاحة المنتج من جديد.',
          jsonb_build_object('order_id',NEW.id,'product_id',NEW.product_id),'order:'||NEW.id::text||':hold-expired:buyer');
        perform public.create_user_notification(NEW.seller_id,'order_expired','انتهت مهلة حجز المنتج','انتهت مهلة الحجز وتمت إعادة إتاحة المخزون.',
          jsonb_build_object('order_id',NEW.id,'product_id',NEW.product_id),'order:'||NEW.id::text||':hold-expired:seller');
      else
        perform public.create_user_notification(NEW.buyer_id,'order_expired','انتهت صلاحية طلب الشراء','انتهت مهلة 48 ساعة دون رد من البائع',
          jsonb_build_object('order_id',NEW.id,'product_id',NEW.product_id),'order:'||NEW.id::text||':expired:buyer');
        perform public.create_user_notification(NEW.seller_id,'order_expired','انتهت صلاحية طلب شراء','انتهت مهلة الرد على طلب الشراء',
          jsonb_build_object('order_id',NEW.id,'product_id',NEW.product_id),'order:'||NEW.id::text||':expired:seller');
      end if;
    elsif NEW.status='cancelled' then
      if auth.uid()=NEW.seller_id then
        perform public.create_user_notification(NEW.buyer_id,'order_updated','ألغى البائع طلب الشراء','ألغى البائع الطلب لسبب متعلق بتوفر المنتج أو حالته.',
          jsonb_build_object('order_id',NEW.id,'product_id',NEW.product_id,'reason',NEW.cancellation_reason),'order:'||NEW.id::text||':seller-cancelled');
      else
        perform public.create_user_notification(NEW.seller_id,'order_updated','تحديث طلب الشراء','ألغى المشتري طلب الشراء',
          jsonb_build_object('order_id',NEW.id,'product_id',NEW.product_id),'order:'||NEW.id::text||':cancelled');
      end if;
    elsif NEW.status='delivered' then
      perform public.create_user_notification(NEW.buyer_id,'order_delivered','أكد البائع تسليم المنتج','يرجى فحص المنتج ثم تأكيد الاستلام لإتمام الطلب',
        jsonb_build_object('order_id',NEW.id,'product_id',NEW.product_id),'order:'||NEW.id::text||':delivered');
    elsif NEW.status='completed' then
      perform public.create_user_notification(NEW.seller_id,'order_completed','تم استلام المنتج','أكد المشتري استلام المنتج وإتمام طلب الشراء',
        jsonb_build_object('order_id',NEW.id,'product_id',NEW.product_id),'order:'||NEW.id::text||':completed:seller');
    end if;
  end if;
  return NEW;
end;
$function$;

CREATE OR REPLACE FUNCTION public.notify_product_review_outcome()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if old.status = 'draft' and new.status = 'published' then
    insert into public.notifications (user_id, type, title, body, data, event_key)
    values (
      new.owner_id,
      'product_published',
      'تم نشر إعلانك',
      'إعلانك «' || new.title || '» اتنشر وبقى ظاهر للمشترين.',
      jsonb_build_object('product_id', new.id),
      'product:' || new.id::text || ':published:' ||
        extract(epoch from clock_timestamp())::bigint::text
    )
    on conflict (event_key) do nothing;
  elsif new.review_rejection_reason is not null
        and new.review_rejection_reason is distinct from old.review_rejection_reason
        and new.status = 'draft' then
    insert into public.notifications (user_id, type, title, body, data, event_key)
    values (
      new.owner_id,
      'product_rejected',
      'إعلانك محتاج تعديل قبل النشر',
      'إعلانك «' || new.title || '» لم يُنشر. السبب: ' ||
        new.review_rejection_reason,
      jsonb_build_object('product_id', new.id),
      'product:' || new.id::text || ':rejected:' ||
        extract(epoch from clock_timestamp())::bigint::text
    )
    on conflict (event_key) do nothing;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.place_auction_bid(p_auction_id uuid, p_max_amount numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := (select auth.uid());
  a public.product_auctions%rowtype;
  v_product public.products%rowtype;
  v_min numeric;
  v_price numeric;
  v_prev_leader uuid;
  v_title text;
  v_outbid_immediately boolean := false;
begin
  if v_uid is null then
    raise exception 'auction_login_required' using errcode = '42501';
  end if;
  p_max_amount := round(p_max_amount, 2);
  if p_max_amount is null or p_max_amount <= 0 then
    raise exception 'auction_invalid_bid' using errcode = '22023';
  end if;
  select * into a from public.product_auctions
   where id = p_auction_id for update;
  if not found then
    raise exception 'auction_not_found' using errcode = 'P0002';
  end if;
  -- Due auctions are settled by cron/service role only; a late bid
  -- simply fails and changes nothing.
  if a.status <> 'active' or a.ends_at <= now() then
    raise exception 'auction_ended' using errcode = '23514';
  end if;
  if a.seller_id = v_uid then
    raise exception 'auction_own_listing' using errcode = '23514';
  end if;
  select * into v_product from public.products where id = a.product_id;
  if v_product.status <> 'published'
     or coalesce(v_product.frozen_by_account, false) then
    raise exception 'auction_listing_unavailable' using errcode = '23514';
  end if;
  if not public.auction_viewer_allowed(a.product_id) then
    raise exception 'auction_audience_restricted' using errcode = '42501';
  end if;
  if not exists (select 1 from public.profiles
                  where id = v_uid and account_status = 'active'
                    and frozen_at is null) then
    raise exception 'auction_account_not_active' using errcode = '42501';
  end if;
  v_title := v_product.title;
  v_prev_leader := a.current_bidder_id;

  if a.current_bidder_id = v_uid then
    -- Leader raising their own proxy maximum: price does not move.
    if p_max_amount <= a.current_max_bid then
      raise exception 'auction_bid_too_low' using errcode = '23514';
    end if;
    insert into public.auction_bids (auction_id, bidder_id, amount, max_amount)
    values (a.id, v_uid, a.current_price, p_max_amount);
    update public.product_auctions
       set current_max_bid = p_max_amount, bid_count = bid_count + 1,
           ends_at = case when ends_at - now() <= interval '2 minutes'
                          then now() + interval '2 minutes' else ends_at end,
           extension_count = extension_count
             + case when ends_at - now() <= interval '2 minutes' then 1 else 0 end,
           updated_at = now()
     where id = a.id returning * into a;
    return public.auction_public_json(a)
      || jsonb_build_object('outbid_immediately', false);
  end if;

  v_min := case when a.bid_count = 0 then a.starting_price
                else a.current_price
                     + public.auction_bid_increment(a.current_price,
                                                    a.bid_increment) end;
  if p_max_amount < v_min then
    raise exception 'auction_bid_too_low' using errcode = '23514';
  end if;

  if a.current_bidder_id is null then
    -- First bid: visible price is the starting price. No reserve
    -- jump; reserve_met (boolean) is derived from the maximum.
    v_price := a.starting_price;
    insert into public.auction_bids (auction_id, bidder_id, amount, max_amount)
    values (a.id, v_uid, v_price, p_max_amount);
    update public.product_auctions
       set current_price = v_price, current_bidder_id = v_uid,
           current_max_bid = p_max_amount, bid_count = bid_count + 1,
           ends_at = case when ends_at - now() <= interval '2 minutes'
                          then now() + interval '2 minutes' else ends_at end,
           extension_count = extension_count
             + case when ends_at - now() <= interval '2 minutes' then 1 else 0 end,
           updated_at = now()
     where id = a.id returning * into a;
  elsif p_max_amount > a.current_max_bid then
    -- Challenger leads. Visible = old leader maximum + increment,
    -- NOT capped at the challenger maximum and NOT raised to the
    -- reserve, so neither secret can be read off the price.
    v_price := a.current_max_bid
      + public.auction_bid_increment(a.current_max_bid, a.bid_increment);
    insert into public.auction_bids (auction_id, bidder_id, amount, max_amount)
    values (a.id, v_uid, v_price, p_max_amount);
    update public.product_auctions
       set current_price = v_price, current_bidder_id = v_uid,
           current_max_bid = p_max_amount, bid_count = bid_count + 1,
           ends_at = case when ends_at - now() <= interval '2 minutes'
                          then now() + interval '2 minutes' else ends_at end,
           extension_count = extension_count
             + case when ends_at - now() <= interval '2 minutes' then 1 else 0 end,
           updated_at = now()
     where id = a.id returning * into a;
    perform public.auction_notify(
      v_prev_leader, 'auction_outbid', 'حد زايد عليك',
      'في مزايدة أعلى منك على «' || coalesce(v_title, '')
        || '»، والسعر الحالي ' || a.current_price::text
        || ' ج.م. زايد تاني لو عايز تكسب.',
      a, 'outbid:' || a.bid_count::text);
  else
    -- Incumbent proxy defends (ties keep the earlier leader).
    -- Visible = challenger maximum + increment, NOT capped at the
    -- leader maximum. Both history rows store the visible price;
    -- the challenger's spent maximum is never published.
    v_price := p_max_amount
      + public.auction_bid_increment(p_max_amount, a.bid_increment);
    insert into public.auction_bids (auction_id, bidder_id, amount, max_amount)
    values (a.id, v_uid, v_price, p_max_amount);
    insert into public.auction_bids
      (auction_id, bidder_id, amount, max_amount, is_auto)
    values (a.id, a.current_bidder_id, v_price, a.current_max_bid, true);
    update public.product_auctions
       set current_price = v_price, bid_count = bid_count + 1,
           ends_at = case when ends_at - now() <= interval '2 minutes'
                          then now() + interval '2 minutes' else ends_at end,
           extension_count = extension_count
             + case when ends_at - now() <= interval '2 minutes' then 1 else 0 end,
           updated_at = now()
     where id = a.id returning * into a;
    v_outbid_immediately := true;
    perform public.auction_notify(
      v_uid, 'auction_outbid', 'مزايدتك مش الأعلى',
      'في مزايدة تلقائية أعلى منك على «' || coalesce(v_title, '')
        || '»، والسعر الحالي ' || a.current_price::text
        || ' ج.م. ارفع أقصى سعر لو عايز تكسب.',
      a, 'outbid:' || a.bid_count::text);
  end if;

  return public.auction_public_json(a)
    || jsonb_build_object('outbid_immediately', v_outbid_immediately);
end;
$function$;

CREATE OR REPLACE FUNCTION public.prevent_bundle_item_changes()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  raise exception 'Bundle order lines are immutable after creation'
    using errcode = '42501';
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.prevent_payment_webhook_event_raw_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if tg_op='DELETE' then
    raise exception 'payment_webhook_events rows are append-only' using errcode='55000';
  end if;
  if new.id is distinct from old.id or new.provider is distinct from old.provider
     or new.event_id is distinct from old.event_id
     or new.provider_transaction_id is distinct from old.provider_transaction_id
     or new.provider_order_id is distinct from old.provider_order_id
     or new.event_kind is distinct from old.event_kind
     or new.payload_hash is distinct from old.payload_hash
     or new.payload is distinct from old.payload
     or new.received_at is distinct from old.received_at then
    raise exception 'raw webhook fields are immutable' using errcode='55000';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.prevent_paymob_webhook_event_raw_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if TG_OP = 'DELETE' then
    raise exception 'paymob_webhook_events rows are never deleted (append-only audit log)' using errcode = '55000';
  end if;
  if new.event_id is distinct from old.event_id
     or new.paymob_transaction_id is distinct from old.paymob_transaction_id
     or new.paymob_order_id is distinct from old.paymob_order_id
     or new.event_kind is distinct from old.event_kind
     or new.payload_hash is distinct from old.payload_hash
     or new.payload is distinct from old.payload
     or new.received_at is distinct from old.received_at
     or new.id is distinct from old.id then
    raise exception 'paymob_webhook_events raw data is immutable; only processed_at / processing_outcome may change' using errcode = '55000';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.process_auction_reminders()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_count integer := 0;
  v_before integer;
  r record;
  a public.product_auctions%rowtype;
begin
  -- Ending soon: one pass per threshold; event_key makes re-runs
  -- and overlapping cron ticks no-ops.
  for r in
    select threshold.suffix, threshold.win, threshold.label
      from (values ('ending_soon_24h', interval '24 hours', 'أقل من يوم'),
                   ('ending_soon_1h', interval '1 hour', 'أقل من ساعة'))
           as threshold(suffix, win, label)
  loop
    for a in
      select * from public.product_auctions
       where status = 'active'
         and ends_at > now()
         and ends_at <= now() + r.win
    loop
      select count(*) into v_before from public.notifications
       where event_key like 'auction:' || a.id::text || ':' || r.suffix || ':%';
      perform public.auction_notify(
        recipient.user_id, 'auction_ending_soon', 'المزاد قرب يخلص',
        'مزاد «' || coalesce(
            (select title from public.products where id = a.product_id), '')
          || '» هيخلص خلال ' || r.label
          || case when a.current_price is not null
                  then '، والسعر الحالي ' || a.current_price::text || ' ج.م.'
                  else '.' end,
        a, r.suffix)
      from (
        select w.user_id from public.auction_watches w
         where w.auction_id = a.id
        union
        select b.bidder_id from public.auction_bids b
         where b.auction_id = a.id
        union
        select a.seller_id
      ) recipient;
      select v_count + count(*) - v_before into v_count
        from public.notifications
       where event_key like 'auction:' || a.id::text || ':' || r.suffix || ':%';
    end loop;
  end loop;

  -- Payment deadline approaching for unpaid auction winners.
  for r in
    select threshold.suffix, threshold.win, threshold.label
      from (values ('payment_deadline_6h', interval '6 hours', '٦ ساعات'),
                   ('payment_deadline_1h', interval '1 hour', 'ساعة واحدة'))
           as threshold(suffix, win, label)
  loop
    for a in
      select pa.* from public.product_auctions pa
        join public.product_orders o on o.id = pa.order_id
       where pa.status = 'ended_won'
         and pa.winner_id is not null
         and o.status = 'accepted'
         and o.payment_status = 'unpaid'
         and coalesce(o.payment_due_at, o.hold_expires_at) > now()
         and coalesce(o.payment_due_at, o.hold_expires_at)
             <= now() + r.win
    loop
      select count(*) into v_before from public.notifications
       where event_key = 'auction:' || a.id::text || ':' || r.suffix
                         || ':' || a.winner_id::text;
      perform public.auction_notify(
        a.winner_id, 'auction_payment_deadline', 'مهلة دفع المزاد قربت تخلص',
        'فاضل أقل من ' || r.label || ' على مهلة دفع مزاد «' || coalesce(
            (select title from public.products where id = a.product_id), '')
          || '» بسعر ' || a.winning_price::text
          || ' ج.م. ادفع من طلباتك قبل ما المهلة تخلص ويتلغي الطلب.',
        a, r.suffix);
      select v_count + count(*) - v_before into v_count
        from public.notifications
       where event_key = 'auction:' || a.id::text || ':' || r.suffix
                         || ':' || a.winner_id::text;
    end loop;
  end loop;

  return v_count;
end;
$function$;

CREATE OR REPLACE FUNCTION public.process_ended_auctions()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_id uuid;
  a public.product_auctions%rowtype;
  v_count integer := 0;
begin
  for v_id in
    select id from public.product_auctions
     where status = 'active' and ends_at <= now()
     order by ends_at
     limit 100
  loop
    begin
      select * into a from public.product_auctions
       where id = v_id for update skip locked;
      if a.id is not null and a.status = 'active' and a.ends_at <= now() then
        perform public.finalize_auction_row(a);
        v_count := v_count + 1;
      end if;
    exception when others then
      update public.product_auctions
         set finalize_error = left(sqlerrm, 500),
             finalize_failed_at = now(), updated_at = now()
       where id = v_id;
    end;
  end loop;
  return v_count;
end;
$function$;

CREATE OR REPLACE FUNCTION public.process_expired_buyer_protection_windows()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_count integer;
begin
  update public.product_orders o set protection_status='expired',updated_at=now()
   where o.buyer_protection_selected=true and o.protection_status='active'
     and o.protection_expires_at<=now()
     and not exists(select 1 from public.buyer_protection_claims c
       where c.order_id=o.id and c.status in ('open','under_review'));
  get diagnostics v_count=row_count;
  update public.seller_settlements s
     set status='eligible',eligible_at=coalesce(s.eligible_at,now()),updated_at=now()
    from public.product_orders o
   where s.order_id=o.id and s.status='on_hold' and o.status='completed'
     and ((o.buyer_protection_selected=false)
       or (o.protection_status='expired' and o.protection_expires_at<=now()));
  return v_count;
end;
$function$;

CREATE OR REPLACE FUNCTION public.process_pending_bundle_orders()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_rows integer := 0;
  v_row record;
  v_claimed_id uuid;
begin
  -- (a) Reminder 6h before a pending bundle expires.
  -- Claim-then-notify (v4): the SELECT below only finds candidates.
  -- Each candidate is FIRST claimed with a guarded UPDATE that sets
  -- reminder_sent_at ONLY if the order is STILL pending and STILL
  -- inside the reminder window. A seller who accepts (or a cancel)
  -- between the SELECT and the claim makes the row miss the WHERE
  -- clause, so no stale reminder is ever sent. The claim also
  -- serializes overlapping cron runs: a second run finds
  -- reminder_sent_at already set and skips the row.
  -- Failure-tolerant by design: each reminder send runs in its own
  -- subtransaction, so a notification failure (bad type, missing
  -- function, transient error) can never abort the expiry work
  -- below. On failure the claim is reset to NULL, so the reminder
  -- is retried on the next cron run instead of being silently lost.
  for v_row in
    select id, buyer_id, seller_id, expires_at
      from public.bundle_orders
     where status = 'pending'
       and expires_at <= now() + interval '6 hours'
       and expires_at > now()
       and reminder_sent_at is null
  loop
    -- Claim the reminder: succeeds only while the order is still
    -- pending and still inside the 6h window. (RETURNING INTO sets
    -- v_claimed_id to NULL when no row matches; it is also reset
    -- explicitly first, so a stale value can never leak across
    -- loop iterations.)
    v_claimed_id := null;
    update public.bundle_orders
       set reminder_sent_at = now()
     where id = v_row.id
       and status = 'pending'
       and expires_at > now()
       and expires_at <= now() + interval '6 hours'
       and reminder_sent_at is null
    returning id into v_claimed_id;
    if v_claimed_id is null then
      -- Order left pending (accepted / cancelled / expired) after
      -- the candidate SELECT — no reminder for it.
      continue;
    end if;

    begin
      perform public.create_user_notification(
        v_row.buyer_id,
        'bundle_order_reminder',
        'تذكير بطلب الباندل',
        'تنتهي صلاحية طلب الباندل خلال 6 ساعات',
        jsonb_build_object('bundle_order_id', v_row.id),
        'bundle_order_reminder:' || v_row.id::text
      );
      v_rows := v_rows + 1;
    exception when others then
      -- Reset the claim so the next cron run retries the reminder.
      -- (The claim UPDATE is outside the subtransaction above, so
      -- the exception does NOT roll it back — the reset is explicit.)
      update public.bundle_orders
         set reminder_sent_at = null
       where id = v_row.id;
      raise warning 'bundle reminder failed for %: %', v_row.id, sqlerrm;
    end;
  end loop;

  -- (b) Expire pending bundles past their 48h deadline.
  -- Guarded UPDATE: the status + deadline conditions live INSIDE the
  -- statement, and UPDATE ... RETURNING yields only the rows the
  -- statement actually changed. A seller who accepts between the
  -- cron's read and this statement can no longer be flipped to
  -- 'expired' — the row no longer matches status='pending'.
  -- Expiry notifications go ONLY to the returned rows.
  for v_row in
    update public.bundle_orders
       set status = 'expired'
     where status = 'pending'
       and expires_at is not null
       and expires_at <= now()
    returning id, buyer_id, seller_id
  loop
    begin
      perform public.create_user_notification(
        v_row.seller_id,
        'order_expired',
        'انتهت صلاحية طلب الباندل',
        'انتهت صلاحية طلب باندل دون رد من البائع',
        jsonb_build_object('bundle_order_id', v_row.id),
        'bundle_order_expired:' || v_row.id::text
      );
    exception when others then
      raise warning 'bundle expiry notification failed for %: %', v_row.id, sqlerrm;
    end;
    v_rows := v_rows + 1;
  end loop;

  -- (c) Expire ACCEPTED bundles whose 24h hold has passed.
  -- Same guarded UPDATE ... RETURNING pattern as (b): an order the
  -- seller marks 'delivered' between the read and this statement is
  -- no longer status='accepted', so it cannot be flipped to expired.
  -- v2 sent no notification here (the bundle-activity trigger is
  -- still follow-up work); v3 notifies the buyer with the existing
  -- 'order_expired' type, so the hold lapse is visible to them.
  for v_row in
    update public.bundle_orders
       set status = 'expired'
     where status = 'accepted'
       and hold_expires_at is not null
       and hold_expires_at <= now()
    returning id, buyer_id, seller_id
  loop
    begin
      perform public.create_user_notification(
        v_row.buyer_id,
        'order_expired',
        'انتهت مهلة حجز الباندل',
        'انتهت مهلة حجز طلب الباندل المقبول وعاد المخزون متاحًا',
        jsonb_build_object('bundle_order_id', v_row.id),
        'bundle_accepted_hold_expired:' || v_row.id::text
      );
    exception when others then
      raise warning 'bundle hold-expiry notification failed for %: %', v_row.id, sqlerrm;
    end;
    v_rows := v_rows + 1;
  end loop;

  return v_rows;
end;
$function$;

CREATE OR REPLACE FUNCTION public.process_pending_product_orders()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_row record;
  a public.product_auctions%rowtype;
  v_title text;
begin
  update public.product_orders
  set status = 'expired', updated_at = now()
  where status = 'pending'
    and expires_at <= now();

  for v_row in
    update public.product_orders
    set status = 'expired', updated_at = now()
    where status = 'accepted'
      and payment_status = 'unpaid'
      and hold_expires_at is not null
      and hold_expires_at <= now()
    returning id, product_id, buyer_id, seller_id, source_auction_id
  loop
    if v_row.source_auction_id is not null then
      update public.product_auctions
         set status = 'ended_unpaid', finalized_at = now(),
             updated_at = now()
       where id = v_row.source_auction_id and status = 'ended_won'
       returning * into a;
      if a.id is not null then
        select title into v_title from public.products
         where id = a.product_id;
        perform public.auction_notify(
          a.seller_id, 'auction_ended', 'الفائز ما دفعش في المهلة',
          'انتهت مهلة دفع مزاد «' || coalesce(v_title, '')
            || '» من غير دفع، فاتلغى الطلب ورجع المنتج متاح.',
          a, 'unpaid_seller');
        perform public.auction_notify(
          a.winner_id, 'auction_ended', 'انتهت مهلة دفع المزاد',
          'انتهت مهلة ٢٤ ساعة لدفع مزاد «' || coalesce(v_title, '')
            || '» من غير دفع، فاتلغى الطلب.',
          a, 'unpaid_winner');
      end if;
    end if;
  end loop;

  with due as (
    update public.product_orders
    set reminder_sent_at = now()
    where status = 'pending'
      and created_at <= now() - interval '24 hours'
      and expires_at > now()
      and reminder_sent_at is null
    returning id, product_id, seller_id
  )
  insert into public.notifications(user_id, type, title, body, data, event_key)
  select seller_id, 'order_reminder', 'تذكير بطلب شراء معلق',
         'لديك طلب شراء ينتظر ردك منذ 24 ساعة',
         jsonb_build_object('order_id', id, 'product_id', product_id),
         'order:' || id::text || ':reminder'
  from due
  on conflict (event_key) do nothing;
end;
$function$;

CREATE OR REPLACE FUNCTION public.redeem_seller_invite(p_token_hash text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
declare v_uid uuid:=auth.uid(); v_email text:=lower(coalesce(auth.jwt()->>'email','')); v_row public.seller_invites;
begin
 if v_uid is null then raise exception 'login_required'; end if;
 update public.seller_invites set redeemed_by=v_uid,redeemed_at=now()
 where token_hash=lower(p_token_hash) and redeemed_by is null and revoked_at is null and expires_at>now()
 and (email is null or lower(email)=v_email)
 returning * into v_row;
 if not found then
   select * into v_row from public.seller_invites where token_hash=lower(p_token_hash) and redeemed_by=v_uid and revoked_at is null;
   if not found then raise exception 'invite_invalid'; end if;
 end if;
 return jsonb_build_object('ok',true,'store_name_hint',v_row.store_name_hint,'max_products',v_row.max_products);
end $function$;

CREATE OR REPLACE FUNCTION public.register_device_token(p_token text, p_platform text DEFAULT 'android'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;

  if p_token is null or length(btrim(p_token)) < 20 or length(p_token) > 4096 then
    raise exception 'Invalid device token' using errcode = '22023';
  end if;

  if p_platform not in ('android', 'ios') then
    raise exception 'Unsupported device platform' using errcode = '22023';
  end if;

  insert into public.device_tokens (
    user_id, token, platform, is_active, updated_at, last_seen_at
  )
  values (
    v_user_id, p_token, p_platform, true, now(), now()
  )
  on conflict (token) do update
  set
    user_id = excluded.user_id,
    platform = excluded.platform,
    is_active = true,
    updated_at = now(),
    last_seen_at = now();
end;
$function$;

CREATE OR REPLACE FUNCTION public.request_account_deletion()
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_user uuid := auth.uid(); v_request uuid;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if exists (select 1 from public.account_deletion_requests
             where user_id = v_user and status in ('pending','processing')) then
    raise exception 'An account deletion request is already active';
  end if;
  insert into public.account_deletion_requests(user_id) values(v_user)
    returning id into v_request;
  update public.profiles
     set account_status = 'deletion_requested', deletion_requested_at = now()
   where id = v_user;
  update public.products set status = 'archived' where owner_id = v_user;
  update public.device_tokens set is_active = false, updated_at = now() where user_id = v_user;
  return v_request;
end;
$function$;

CREATE OR REPLACE FUNCTION public.request_bundle_order_postponement(p_bundle_order_id uuid, p_requested_until timestamp with time zone)
 RETURNS bundle_orders
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_order public.bundle_orders;
begin
  -- NULL is rejected explicitly (the single-order RPC accepts a NULL
  -- deadline and then writes hold_expires_at = NULL on approval).
  if p_requested_until is null then
    raise exception 'A postponement deadline is required' using errcode = '22023';
  end if;

  select * into v_order
    from public.bundle_orders
   where id = p_bundle_order_id
     and buyer_id = (select auth.uid())
     and status = 'accepted'
     for update;
  if not found then
    raise exception 'Accepted bundle order not found' using errcode = '23514';
  end if;

  if v_order.hold_expires_at is null then
    raise exception 'The bundle order has no active hold' using errcode = '23514';
  end if;
  if v_order.postponement_extension_count >= 1 then
    raise exception 'The postponement was already used for this bundle order'
      using errcode = '23514';
  end if;
  -- The limit is hold_expires_at + 7 days (design doc §5), and the new
  -- deadline must extend the current hold. The single-order RPC checks
  -- against now() + 7 days, which gives 6 days when the hold expires
  -- in 24h — v2 follows the design doc instead.
  if p_requested_until <= v_order.hold_expires_at
     or p_requested_until > v_order.hold_expires_at + interval '7 days' then
    raise exception 'Requested deadline must extend the current hold by no more than 7 days after the hold expires'
      using errcode = '23514';
  end if;

  update public.bundle_orders
     set postponement_requested_at = now(),
         postponement_requested_until = p_requested_until
   where id = p_bundle_order_id
  returning * into v_order;
  return v_order;
end;
$function$;

CREATE OR REPLACE FUNCTION public.request_order_postponement(p_order_id uuid, p_requested_until timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_order public.product_orders%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  select * into v_order from public.product_orders
   where id = p_order_id for update;
  if not found or v_order.buyer_id <> auth.uid() then
    raise exception 'Order not found or not accessible' using errcode = '42501';
  end if;
  if v_order.source_auction_id is not null then
    raise exception 'auction_order_no_postponement' using errcode = '23514';
  end if;
  if v_order.payment_status = 'paid' then
    raise exception 'paid_order_no_postponement' using errcode = '23514';
  end if;
  if v_order.status <> 'accepted' or v_order.hold_expires_at <= now() then
    raise exception 'Order is not eligible for postponement'
      using errcode = '23514';
  end if;
  if v_order.postponement_extension_count >= 1
     or v_order.postponement_requested_at is not null then
    raise exception 'Only one postponement request is allowed'
      using errcode = '23514';
  end if;
  if p_requested_until <= v_order.hold_expires_at
     or p_requested_until > now() + interval '7 days' then
    raise exception 'Requested deadline must extend the current hold by no more than 7 days'
      using errcode = '23514';
  end if;
  update public.product_orders
     set postponement_requested_at = now(),
         postponement_requested_until = p_requested_until
   where id = p_order_id;
  perform public.create_user_notification(
    v_order.seller_id, 'order_updated', 'طلب تأجيل طلب الشراء',
    'طلب المشتري تمديد مهلة الحجز. يرجى مراجعة الطلب.',
    jsonb_build_object('order_id', p_order_id),
    'order:' || p_order_id::text || ':postponement-request');
end;
$function$;

CREATE OR REPLACE FUNCTION public.require_kenza_admin()
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if (select auth.uid()) is null or not public.is_kenza_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION public.require_verified_bundle_delivery_snapshot()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if current_setting('kenza.delivery_verified', true) is distinct from 'true' then
    raise exception 'Delivery coverage must be verified by Kenza before creating a bundle order'
      using errcode = '42501';
  end if;
  if new.delivery_service_area_id is null or new.delivery_address is null
     or new.delivery_latitude is null or new.delivery_longitude is null
     or new.delivery_road_distance_km is null then
    raise exception 'Delivery address and verified route are required'
      using errcode = '23514';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.require_verified_delivery_snapshot()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if new.fulfillment_method='personal_pickup' then
    if new.delivery_service_area_id is not null or new.delivery_address is not null
       or new.delivery_latitude is not null or new.delivery_longitude is not null
       or new.delivery_road_distance_km is not null then
      raise exception 'Personal pickup orders must not carry a delivery route' using errcode='23514';
    end if;
    -- Seller address/phone are exposed only after acceptance; the
    -- snapshot is populated by trg_zz_pickup_snapshot_guard on the
    -- pending -> accepted transition.
    new.pickup_address_snapshot := null;
    return new;
  end if;
  new.pickup_address_snapshot := null;
  if current_setting('kenza.delivery_verified',true) is distinct from 'true' then
    raise exception 'Delivery coverage must be verified by Kanza before creating an order' using errcode='42501';
  end if;
  if new.delivery_service_area_id is null or new.delivery_address is null
     or new.delivery_latitude is null or new.delivery_longitude is null
     or new.delivery_road_distance_km is null then
    raise exception 'Delivery address and verified route are required' using errcode='23514';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.reset_product_moderation_after_image_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  affected_product_ids uuid[];
  affected_product_id uuid;
  affected_owner_id uuid;
begin
  if tg_op = 'UPDATE'
     and old.id is not distinct from new.id
     and old.product_id is not distinct from new.product_id
     and old.storage_path is not distinct from new.storage_path
     and old.alt_text is not distinct from new.alt_text
     and old.created_at is not distinct from new.created_at then
    -- No image content/ownership change: preserve moderation on reorder/no-op.
    return null;
  end if;

  if tg_op = 'DELETE' then
    affected_product_ids := array[old.product_id];
  elsif tg_op = 'UPDATE' and old.product_id is distinct from new.product_id then
    -- Moving an image affects both the product that lost it and the product
    -- that received it; neither product may retain stale moderation.
    affected_product_ids := array[old.product_id, new.product_id];
  else
    affected_product_ids := array[new.product_id];
  end if;

  foreach affected_product_id in array affected_product_ids loop
    if affected_product_id is null then
      continue;
    end if;

    select p.owner_id
      into affected_owner_id
    from public.products p
    where p.id = affected_product_id;

    -- During a product deletion cascade the parent row may no longer exist.
    if affected_owner_id is not null then
      update public.products
         set status = 'draft'
       where id = affected_product_id
         and status = 'published';

      insert into public.product_moderation (
        product_id, owner_id, status, result, reviewed_at, updated_at
      )
      values (
        affected_product_id, affected_owner_id, 'pending', null, null, now()
      )
      on conflict (product_id) do update
        set owner_id = excluded.owner_id,
            status = 'pending',
            result = null,
            reviewed_at = null,
            updated_at = now();
    end if;
  end loop;

  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.resolve_buyer_protection_claim(p_claim_id uuid, p_upheld boolean, p_return_shipping_fee_cents bigint DEFAULT 0, p_resolution_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_claim public.buyer_protection_claims%rowtype;
  v_is_admin boolean := public.is_kenza_admin();
begin
  if coalesce(auth.role(), '') <> 'service_role' and not v_is_admin then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  select * into v_claim from public.buyer_protection_claims
  where id = p_claim_id for update;
  if not found then
    raise exception 'claim_not_found' using errcode = 'P0002';
  end if;
  if v_claim.status not in ('open', 'under_review') then
    raise exception 'claim_already_resolved' using errcode = '23514';
  end if;
  if p_return_shipping_fee_cents is null or p_return_shipping_fee_cents < 0 then
    raise exception 'invalid_return_shipping_fee' using errcode = '22023';
  end if;
  update public.buyer_protection_claims set
    status = case when p_upheld then 'upheld' else 'rejected' end,
    seller_fault_confirmed = p_upheld,
    return_shipping_fee_cents = p_return_shipping_fee_cents,
    return_shipping_payer = case when p_upheld then 'seller'
                                 else 'not_applicable' end,
    resolution_note = nullif(trim(coalesce(p_resolution_note, '')), ''),
    resolved_at = now()
  where id = p_claim_id;
  if p_upheld then
    update public.product_orders set
      protection_status = 'resolved_buyer', admin_review_required = true,
      admin_review_reason =
        'Buyer protection claim upheld; provider refund must be reviewed',
      updated_at = now()
    where id = v_claim.order_id;
    update public.seller_settlements set status = 'cancelled',
      updated_at = now()
    where order_id = v_claim.order_id and status <> 'paid';
    update public.payments set status = 'refund_required',
      last_error = 'Buyer protection claim upheld; refund action required'
    where order_id = v_claim.order_id and status = 'paid';
  else
    update public.product_orders set protection_status = 'resolved_seller',
      updated_at = now()
    where id = v_claim.order_id;
    update public.seller_settlements set status = 'eligible',
      eligible_at = coalesce(eligible_at, now()), updated_at = now()
    where order_id = v_claim.order_id and status = 'on_hold';
  end if;
  if v_is_admin then
    perform public.log_admin_action(
      case when p_upheld then 'uphold_claim' else 'reject_claim' end,
      'buyer_protection_claim', p_claim_id::text, p_resolution_note);
  end if;
end;
$function$;

CREATE OR REPLACE FUNCTION public.respond_bundle_order_postponement(p_bundle_order_id uuid, p_approve boolean)
 RETURNS bundle_orders
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_order public.bundle_orders;
begin
  -- NULL is rejected explicitly (the single-order RPC treats NULL as
  -- an implicit rejection — an ambiguous caller input).
  if p_approve is null then
    raise exception 'An explicit approve/reject decision is required'
      using errcode = '22023';
  end if;

  select * into v_order
    from public.bundle_orders
   where id = p_bundle_order_id
     and seller_id = (select auth.uid())
     and status = 'accepted'
     for update;
  if not found then
    raise exception 'Accepted bundle order not found' using errcode = '23514';
  end if;
  if v_order.postponement_requested_until is null then
    raise exception 'No postponement request is pending' using errcode = '23514';
  end if;

  if p_approve then
    update public.bundle_orders
       set hold_expires_at = postponement_requested_until,
           postponement_requested_at = null,
           postponement_requested_until = null,
           postponement_extension_count = postponement_extension_count + 1
     where id = p_bundle_order_id
    returning * into v_order;
  else
    update public.bundle_orders
       set postponement_requested_at = null,
           postponement_requested_until = null
     where id = p_bundle_order_id
    returning * into v_order;
  end if;
  return v_order;
end;
$function$;

CREATE OR REPLACE FUNCTION public.respond_order_postponement(p_order_id uuid, p_approve boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_order public.product_orders%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  select * into v_order from public.product_orders
   where id = p_order_id for update;
  if not found or v_order.seller_id <> auth.uid() then
    raise exception 'Order not found or not accessible' using errcode = '42501';
  end if;
  if v_order.source_auction_id is not null then
    raise exception 'auction_order_no_postponement' using errcode = '23514';
  end if;
  if v_order.payment_status = 'paid' then
    raise exception 'paid_order_no_postponement' using errcode = '23514';
  end if;
  if v_order.status <> 'accepted'
     or v_order.postponement_requested_at is null
     or v_order.hold_expires_at <= now() then
    raise exception 'No active postponement request' using errcode = '23514';
  end if;
  update public.product_orders
     set hold_expires_at = case when p_approve
                                then v_order.postponement_requested_until
                                else hold_expires_at end,
         postponement_extension_count = postponement_extension_count
           + case when p_approve then 1 else 0 end,
         postponement_requested_at = null,
         postponement_requested_until = null
   where id = p_order_id;
  perform public.create_user_notification(
    v_order.buyer_id, 'order_updated',
    case when p_approve then 'تمت الموافقة على التأجيل'
         else 'لم يوافق البائع على التأجيل' end,
    case when p_approve then 'وافق البائع على تمديد مهلة الحجز.'
         else 'رفض البائع تمديد مهلة الحجز. ما زالت المهلة الأصلية سارية.' end,
    jsonb_build_object('order_id', p_order_id),
    'order:' || p_order_id::text
      || case when p_approve then ':postponement-approved'
              else ':postponement-declined' end);
end;
$function$;

CREATE OR REPLACE FUNCTION public.retry_stuck_product_image_reviews()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_project_url text;
  v_count integer := 0;
  r record;
  v_token text;
begin
  -- Final sweep: retries exhausted and still failing -> tell the seller
  -- (setting review_rejection_reason fires the notification trigger).
  update public.products p
  set review_rejection_reason =
    'تعذر إكمال مراجعة صور إعلانك بعد عدة محاولات تلقائية. لم يتم نشر المنتج؛ افتح الإعلان وحاول النشر مرة أخرى.'
  from public.product_moderation pm
  where pm.product_id = p.id
    and p.status = 'draft'
    and pm.attempt_count >= 5
    and pm.last_error is not null
    and pm.status in ('processing', 'review_required')
    and pm.updated_at < now() - interval '5 minutes'
    and (pm.next_retry_at is null or pm.next_retry_at <= now())
    and p.review_rejection_reason is distinct from
      'تعذر إكمال مراجعة صور إعلانك بعد عدة محاولات تلقائية. لم يتم نشر المنتج؛ افتح الإعلان وحاول النشر مرة أخرى.';

  update public.product_moderation pm
  set status = 'review_required', next_retry_at = null, updated_at = now()
  from public.products p
  where pm.product_id = p.id
    and p.status = 'draft'
    and pm.attempt_count >= 5
    and pm.last_error is not null
    and pm.status in ('processing', 'review_required')
    and pm.updated_at < now() - interval '5 minutes'
    and (pm.next_retry_at is null or pm.next_retry_at <= now());

  select decrypted_secret into v_project_url
  from vault.decrypted_secrets
  where name = 'kenza_project_url'
  limit 1;
  if v_project_url is null or to_regnamespace('net') is null then
    raise warning 'Image review retry skipped: kenza_project_url vault secret or pg_net missing';
    return 0;
  end if;

  for r in
    select pm.product_id, pm.attempt_count
    from public.product_moderation pm
    join public.products p on p.id = pm.product_id
    where p.status = 'draft'
      and pm.attempt_count < 5
      and (
        (pm.status = 'processing'
          and pm.updated_at < now() - interval '5 minutes'
          and (pm.next_retry_at is null or pm.next_retry_at <= now()))
        or
        (pm.status = 'review_required'
          and pm.last_error is not null
          and pm.next_retry_at is not null
          and pm.next_retry_at <= now())
      )
    order by pm.updated_at
    limit 10
    for update of pm skip locked
  loop
    v_token := gen_random_uuid()::text || gen_random_uuid()::text;
    update public.product_moderation
    set status = 'processing',
        attempt_count = attempt_count + 1,
        retry_claim_hash = encode(extensions.digest(v_token, 'sha256'), 'hex'),
        retry_claim_expires_at = now() + interval '10 minutes',
        -- Backoff before the NEXT retry if this one also fails:
        -- 5, 15, 45, 135, 405 minutes.
        next_retry_at = now() + interval '5 minutes' * power(3, r.attempt_count),
        updated_at = now()
    where product_id = r.product_id;

    perform net.http_post(
      url := v_project_url || '/functions/v1/review-product-images',
      body := jsonb_build_object(
        'product_id', r.product_id,
        'internal_retry', true,
        'claim_token', v_token
      ),
      headers := jsonb_build_object('Content-Type', 'application/json'),
      timeout_milliseconds := 10000
    );
    v_count := v_count + 1;
  end loop;

  return v_count;
end;
$function$;

CREATE OR REPLACE FUNCTION public.review_pro_seller_request(p_request_id uuid, p_decision text, p_admin_note text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_admin_id uuid := auth.uid();
  v_request public.pro_seller_requests%rowtype;
  v_store_id uuid;
begin
  if v_admin_id is null or not public.is_kenza_admin() then
    raise exception 'Admin access required';
  end if;
  if p_decision not in ('approved','rejected') then
    raise exception 'Decision must be approved or rejected';
  end if;
  if p_admin_note is not null and char_length(btrim(p_admin_note)) > 1000 then
    raise exception 'Admin note is too long';
  end if;

  select * into v_request
  from public.pro_seller_requests
  where id=p_request_id
  for update;

  if not found then raise exception 'Request not found'; end if;
  if v_request.status <> 'pending' then raise exception 'Request is no longer pending'; end if;

  update public.pro_seller_requests
  set status=p_decision, admin_note=nullif(btrim(p_admin_note), ''),
      reviewed_by=v_admin_id, reviewed_at=now(), updated_at=now()
  where id=p_request_id;

  if p_decision='approved' then
    insert into public.account_roles(user_id, role, is_active, granted_by, granted_at)
    values (v_request.user_id, 'pro_seller', true, v_admin_id, now())
    on conflict (user_id, role) do update
      set is_active=true, granted_by=excluded.granted_by, granted_at=excluded.granted_at;

    insert into public.stores(owner_id, store_name, store_type, description)
    values (v_request.user_id, v_request.requested_store_name, v_request.store_type, v_request.store_description)
    returning id into v_store_id;
  end if;
  return v_store_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.revoke_kenza_admin(p_user_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  if auth.uid() is null or not public.is_kenza_super_admin() then
    raise exception 'Super-admin access required';
  end if;
  if p_user_id=auth.uid() then raise exception 'Cannot revoke the active super-admin from itself'; end if;
  update public.admin_accounts
  set is_active=false
  where user_id=p_user_id and is_super_admin=false;
end;
$function$;

CREATE OR REPLACE FUNCTION public.search_products(search_query text DEFAULT ''::text, p_category_id uuid DEFAULT NULL::uuid, p_min_price numeric DEFAULT NULL::numeric, p_max_price numeric DEFAULT NULL::numeric, p_sort text DEFAULT 'relevance'::text, p_limit integer DEFAULT 20, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare
 v_query text; v_terms text[] := array[]::text[]; v_expanded_terms text[] := array[]::text[];
 v_sort text; v_limit integer; v_offset integer; v_total_count bigint := 0; v_items jsonb := '[]'::jsonb;
begin
 v_query := left(public.normalize_search_text(coalesce(search_query,'')),120);
 v_query := replace(replace(replace(v_query,E'\\',''),'%',''),'_','');
 if v_query <> '' then
  select coalesce(array_agg(distinct token),array[]::text[]) into v_terms
  from pg_catalog.unnest(pg_catalog.regexp_split_to_array(v_query,'[[:space:]]+')) as tokens(token)
  where char_length(token)>=2;
 end if;
 select coalesce(array_agg(distinct term),v_terms) into v_expanded_terms
 from (
  select tokens.token as term from pg_catalog.unnest(v_terms) as tokens(token)
  union all
  select s.normalized_canonical from public.search_synonyms s
   where s.is_active and s.normalized_alias=any(v_terms)
    and (s.category_id is null or s.category_id=p_category_id)
  union all
  select s.normalized_alias from public.search_synonyms s
   where s.is_active and s.normalized_canonical=any(v_terms)
    and (s.category_id is null or s.category_id=p_category_id)
 ) expanded;
 v_sort := case when p_sort in ('relevance','newest','price_low','price_high') then p_sort else 'relevance' end;
 v_limit := greatest(1,least(coalesce(p_limit,20),50));
 v_offset := greatest(0,least(coalesce(p_offset,0),100000));
 with recursive category_scope(id) as (
  select c.id from public.categories c where c.id=p_category_id and c.is_active
  union all
  select child.id from public.categories child join category_scope parent on child.parent_id=parent.id where child.is_active
 ),
 matched as (
  select p.id,p.price,p.created_at,
   (
    case when v_query<>'' and p.search_title_normalized=v_query then 10000
         when v_query<>'' and p.search_title_normalized like v_query||'%' then 8000
         when v_query<>'' and p.search_title_normalized like '%'||v_query||'%' then 6000 else 0 end
    + case when v_query<>'' and p.search_custom_category_normalized=v_query then 5800
           when v_query<>'' and p.search_custom_category_normalized like v_query||'%' then 4600
           when v_query<>'' and p.search_custom_category_normalized like '%'||v_query||'%' then 3600 else 0 end
    + case when v_query<>'' and (c.search_name_ar_normalized=v_query or c.search_name_en_normalized=v_query or c.search_name_fr_normalized=v_query) then 4200
           when v_query<>'' and (c.search_name_ar_normalized like '%'||v_query||'%' or c.search_name_en_normalized like '%'||v_query||'%' or c.search_name_fr_normalized like '%'||v_query||'%') then 3000 else 0 end
    + case when v_query<>'' and p.search_description_normalized like '%'||v_query||'%' then 1200 else 0 end
    + coalesce((select count(*)*40 from pg_catalog.unnest(v_expanded_terms) as terms(term) where p.search_title_normalized like '%'||term||'%'),0)
    + coalesce((select count(*)*32 from pg_catalog.unnest(v_expanded_terms) as terms(term) where p.search_custom_category_normalized like '%'||term||'%'),0)
    + coalesce((select count(*)*24 from pg_catalog.unnest(v_expanded_terms) as terms(term) where c.search_name_ar_normalized like '%'||term||'%' or c.search_name_en_normalized like '%'||term||'%' or c.search_name_fr_normalized like '%'||term||'%'),0)
    + coalesce((select count(*)*10 from pg_catalog.unnest(v_expanded_terms) as terms(term) where p.search_description_normalized like '%'||term||'%'),0)
   )::numeric as relevance_score
  from public.products p left join public.categories c on c.id=p.category_id
  where p.status='published'
   and (p_category_id is null or p.category_id in (select id from category_scope))
   and (p_min_price is null or p.price>=p_min_price)
   and (p_max_price is null or p.price<=p_max_price)
   and (v_query='' or p.search_title_normalized like '%'||v_query||'%'
    or p.search_custom_category_normalized like '%'||v_query||'%'
    or p.search_description_normalized like '%'||v_query||'%'
    or c.search_name_ar_normalized like '%'||v_query||'%'
    or c.search_name_en_normalized like '%'||v_query||'%'
    or c.search_name_fr_normalized like '%'||v_query||'%'
    or exists (select 1 from pg_catalog.unnest(v_expanded_terms) as terms(term)
     where p.search_title_normalized like '%'||term||'%'
      or p.search_custom_category_normalized like '%'||term||'%'
      or p.search_description_normalized like '%'||term||'%'
      or c.search_name_ar_normalized like '%'||term||'%'
      or c.search_name_en_normalized like '%'||term||'%'
      or c.search_name_fr_normalized like '%'||term||'%'))
 ),
 counted as (select count(*)::bigint as total_count from matched),
 ordered as (
  select m.*,row_number() over(order by
   case when v_sort='relevance' then m.relevance_score end desc nulls last,
   case when v_sort='newest' then m.created_at end desc nulls last,
   case when v_sort='price_low' then m.price end asc nulls last,
   case when v_sort='price_high' then m.price end desc nulls last,
   m.created_at desc,m.id) as row_number
  from matched m
 ),
 page as (select * from ordered where row_number>v_offset and row_number<=v_offset+v_limit)
 select counted.total_count,
  coalesce((select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id',page.id,'score',page.relevance_score) order by page.row_number) from page),'[]'::jsonb)
 into v_total_count,v_items from counted;
 return pg_catalog.jsonb_build_object('items',v_items,'total_count',v_total_count,'has_more',v_total_count>(v_offset+v_limit),'limit',v_limit,'offset',v_offset);
end;
$function$;

CREATE OR REPLACE FUNCTION public.seller_invite_add_image(p_product_id uuid, p_storage_path text, p_sort_order integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_uid uuid:=auth.uid(); v_id uuid;
begin
 if v_uid is null or not exists(select 1 from public.seller_invites where redeemed_by=v_uid and revoked_at is null) then raise exception 'invite_required'; end if;
 if not exists(select 1 from public.products where id=p_product_id and owner_id=v_uid and status='draft') then raise exception 'product_invalid'; end if;
 if p_storage_path not like v_uid::text||'/'||p_product_id::text||'/%' then raise exception 'path_invalid'; end if;
 if (select count(*) from public.product_images where product_id=p_product_id)>=8 then raise exception 'image_limit'; end if;
 insert into public.product_images(product_id,storage_path,sort_order) values(p_product_id,p_storage_path,coalesce(p_sort_order,0)) returning id into v_id;
 return jsonb_build_object('id',v_id);
end $function$;

CREATE OR REPLACE FUNCTION public.seller_invite_create_product(p_title text, p_description text, p_price numeric, p_category_id uuid, p_condition text, p_quantity integer DEFAULT 1, p_audience text DEFAULT 'all'::text, p_defects text DEFAULT NULL::text, p_brand text DEFAULT NULL::text, p_size text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_uid uuid:=auth.uid(); v_max int; v_count int; v_product public.products;
begin
 select max_products into v_max from public.seller_invites where redeemed_by=v_uid and revoked_at is null limit 1;
 if v_uid is null or v_max is null then raise exception 'invite_required'; end if;
 if not exists(select 1 from public.stores where owner_id=v_uid) then raise exception 'store_required'; end if;
 select count(*) into v_count from public.products where owner_id=v_uid;
 if v_count>=v_max then raise exception 'product_limit'; end if;
 if p_price is null or p_price<=0 then raise exception 'price_invalid'; end if;
 insert into public.products(owner_id,title,description,price,category_id,condition,quantity,audience,defects,brand,size,status)
 values(v_uid,btrim(p_title),nullif(btrim(coalesce(p_description,'')),''),p_price,p_category_id,p_condition,greatest(coalesce(p_quantity,1),0),coalesce(p_audience,'all'),nullif(btrim(coalesce(p_defects,'')),''),nullif(btrim(coalesce(p_brand,'')),''),nullif(btrim(coalesce(p_size,'')),''),'draft')
 returning * into v_product;
 return jsonb_build_object('id',v_product.id,'status',v_product.status);
end $function$;

CREATE OR REPLACE FUNCTION public.seller_invite_create_store(p_name text, p_type text, p_description text DEFAULT NULL::text, p_facebook text DEFAULT NULL::text, p_instagram text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_uid uuid:=auth.uid(); v_store public.stores;
begin
 if v_uid is null or not exists(select 1 from public.seller_invites where redeemed_by=v_uid and revoked_at is null) then raise exception 'invite_required'; end if;
 if p_type not in ('online_store','physical_shop','wekala_corner','local_brands') then raise exception 'store_type_invalid'; end if;
 insert into public.stores(owner_id,store_name,store_type,description,facebook_url,instagram_url)
 values(v_uid,btrim(p_name),p_type,nullif(btrim(coalesce(p_description,'')),''),nullif(btrim(coalesce(p_facebook,'')),''),nullif(btrim(coalesce(p_instagram,'')),''))
 on conflict(owner_id) do update set store_name=excluded.store_name,store_type=excluded.store_type,description=excluded.description,facebook_url=excluded.facebook_url,instagram_url=excluded.instagram_url,updated_at=now()
 returning * into v_store;
 return jsonb_build_object('id',v_store.id,'store_name',v_store.store_name);
end $function$;

CREATE OR REPLACE FUNCTION public.seller_invite_status()
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
 select coalesce((select jsonb_build_object('invited',true,'store_name_hint',store_name_hint,'max_products',max_products,
 'product_count',(select count(*) from public.products p where p.owner_id=auth.uid()))
 from public.seller_invites where redeemed_by=auth.uid() and revoked_at is null limit 1),
 jsonb_build_object('invited',false));
$function$;

CREATE OR REPLACE FUNCTION public.set_ai_usage_admin_audit()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
  new.updated_at := now();
  new.updated_by := auth.uid();
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.set_auction_watch(p_auction_id uuid, p_watch boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := (select auth.uid());
  v_product_id uuid;
begin
  if v_uid is null then
    raise exception 'auction_login_required' using errcode = '42501';
  end if;
  select product_id into v_product_id from public.product_auctions
   where id = p_auction_id;
  if v_product_id is null then
    raise exception 'auction_not_found' using errcode = 'P0002';
  end if;
  if not public.auction_viewer_allowed(v_product_id) then
    raise exception 'auction_audience_restricted' using errcode = '42501';
  end if;
  if p_watch then
    insert into public.auction_watches (user_id, auction_id)
    values (v_uid, p_auction_id) on conflict do nothing;
  else
    delete from public.auction_watches
     where user_id = v_uid and auction_id = p_auction_id;
  end if;
  return p_watch;
end;
$function$;

CREATE OR REPLACE FUNCTION public.set_bundle_order_expiry()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if new.status = 'pending' and new.expires_at is null then
    new.expires_at := now() + interval '48 hours';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.set_location_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'public'
AS $function$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.set_payments_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  new.updated_at := now();
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.set_product_order_expiry()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if tg_op = 'INSERT' then
    new.expires_at := new.created_at + interval '48 hours';
    new.reminder_sent_at := null;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.set_product_pickup_point(p_product_id uuid, p_latitude double precision, p_longitude double precision)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF p_latitude IS NULL OR p_longitude IS NULL
     OR p_latitude < -90 OR p_latitude > 90
     OR p_longitude < -180 OR p_longitude > 180 THEN
    RAISE EXCEPTION 'Invalid coordinates' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.products p
    WHERE p.id = p_product_id AND p.owner_id = (SELECT auth.uid())
  ) THEN
    RAISE EXCEPTION 'Product not found or not owned by current user'
      USING ERRCODE = '42501';
  END IF;

  INSERT INTO public.product_pickup_points(product_id, location, updated_at)
  VALUES (
    p_product_id,
    extensions.st_setsrid(
      extensions.st_makepoint(p_longitude, p_latitude), 4326
    ),
    pg_catalog.now()
  )
  ON CONFLICT (product_id) DO UPDATE
    SET location = EXCLUDED.location,
        updated_at = pg_catalog.now();
END;
$function$;

CREATE OR REPLACE FUNCTION public.set_seller_public_location_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  new.updated_at = now();
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.submit_pro_seller_request(p_store_name text, p_store_type text, p_store_description text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_request_id uuid;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;
  if char_length(btrim(coalesce(p_store_name,''))) not between 2 and 100 then
    raise exception 'Store name must be between 2 and 100 characters';
  end if;
  if p_store_type not in (
    'wekala_markets',
    'social_stores',
    'kenza_stock',
    'local_brands',
    'wekala_corner',
    'online_store',
    'individual_seller',
    'physical_shop'
  ) then
    raise exception 'Invalid store type';
  end if;
  if p_store_description is not null and char_length(btrim(p_store_description)) > 1000 then
    raise exception 'Store description is too long';
  end if;
  if exists (
    select 1 from public.account_roles r
    where r.user_id=v_user_id and r.role='pro_seller' and r.is_active
  ) then
    raise exception 'Account is already a Pro Seller';
  end if;
  if exists (select 1 from public.stores s where s.owner_id=v_user_id) then
    raise exception 'A store already exists for this account';
  end if;
  insert into public.pro_seller_requests(
    user_id, requested_store_name, store_type, store_description
  )
  values (
    v_user_id, btrim(p_store_name), p_store_type,
    nullif(btrim(p_store_description),'')
  )
  returning id into v_request_id;
  return v_request_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.submit_user_report(p_product_id uuid, p_reason text, p_details text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_reporter uuid := (select auth.uid());
  v_owner uuid;
  v_id uuid;
begin
  if v_reporter is null then
    raise exception 'authentication_required' using errcode = '42501';
  end if;
  if not public.is_active_member_profile(v_reporter) then
    raise exception 'account_not_active' using errcode = '42501';
  end if;
  select owner_id into v_owner from public.products where id = p_product_id;
  if v_owner is null then
    raise exception 'product_not_found' using errcode = 'P0002';
  end if;
  if v_owner = v_reporter then
    raise exception 'cannot_report_own_product' using errcode = '23514';
  end if;
  if exists (
    select 1 from public.user_reports
    where reporter_id = v_reporter and product_id = p_product_id
      and status in ('open', 'under_review')
  ) then
    raise exception 'report_already_open' using errcode = '23505';
  end if;
  insert into public.user_reports
    (reporter_id, reported_user_id, product_id, reason, details)
  values (v_reporter, v_owner, p_product_id, p_reason,
          nullif(trim(coalesce(p_details, '')), ''))
  returning id into v_id;
  return v_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.sync_member_public_profile()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  normalized_name text;
begin
  normalized_name := pg_catalog.regexp_replace(
    pg_catalog.btrim(coalesce(new.display_name, '')),
    '[[:space:]]+',
    ' ',
    'g'
  );

  insert into public.member_public_profiles (id, first_name, avatar_url, updated_at)
  values (
    new.id,
    coalesce(nullif(pg_catalog.split_part(normalized_name, ' ', 1), ''), 'عضو كنزة هب'),
    new.avatar_url,
    now()
  )
  on conflict (id) do update
  set first_name = excluded.first_name,
      avatar_url = excluded.avatar_url,
      updated_at = now();

  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.touch_last_active()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  update public.member_public_profiles
  set last_active_at = pg_catalog.now()
  where id = (select auth.uid());
end;
$function$;

CREATE OR REPLACE FUNCTION public.unfreeze_my_account()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  update public.profiles
     set account_status = 'active', frozen_at = null
   where id = v_user and account_status = 'frozen';
  if not found then raise exception 'Account is not frozen'; end if;
  update public.products
     set status = 'published', frozen_by_account = false
   where owner_id = v_user and frozen_by_account = true;
end;
$function$;

CREATE OR REPLACE FUNCTION public.validate_bundle_order_status_transition()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_line record;
  v_rows integer;
  v_subtotal numeric(12,2);
  v_pieces integer;
begin
  -- updated_at is maintained on EVERY update of bundle_orders, not
  -- only on status changes: postponement requests/responses and the
  -- reminder_sent_at claim change order data without touching status.
  -- The status-transition logic below stays conditional on the status
  -- actually changing. (v4: the trigger used to fire on UPDATE OF
  -- status only, so those updates left updated_at stale.)
  new.updated_at := now();

  if new.status is distinct from old.status then
    -- (a) Allowed transitions (same 7-state machine as product_orders).
    if not ((old.status = 'pending' and new.status in ('accepted','rejected','cancelled','expired'))
      or (old.status = 'accepted' and new.status in ('cancelled','expired','delivered'))
      or (old.status = 'delivered' and new.status = 'completed')) then
      raise exception 'Invalid bundle-order status transition: % -> %',
        old.status, new.status using errcode = '23514';
    end if;

    -- (b) Actor checks (server-side, second layer under the
    -- per-transition RLS policies). Only the party that may perform a
    -- transition can perform it, even through a SECURITY DEFINER
    -- caller. 'expired' has no actor check on purpose: the cron caller
    -- has no auth.uid(), and no client policy can reach 'expired'.
    if new.status in ('accepted', 'rejected') then
      if (select auth.uid()) is distinct from old.seller_id then
        raise exception 'Only the seller can accept or reject a bundle order'
          using errcode = '42501';
      end if;
    elsif old.status = 'pending' and new.status = 'cancelled' then
      if (select auth.uid()) is distinct from old.buyer_id then
        raise exception 'Only the buyer can cancel a pending bundle order'
          using errcode = '42501';
      end if;
    elsif old.status = 'accepted' and new.status = 'delivered' then
      if (select auth.uid()) is distinct from old.seller_id then
        raise exception 'Only the seller can mark a bundle order as delivered'
          using errcode = '42501';
      end if;
    elsif old.status = 'delivered' and new.status = 'completed' then
      if (select auth.uid()) is distinct from old.buyer_id then
        raise exception 'Only the buyer can confirm receipt of a bundle order'
          using errcode = '42501';
      end if;
    elsif old.status = 'accepted' and new.status = 'cancelled' then
      if (select auth.uid()) is distinct from old.buyer_id
         and (select auth.uid()) is distinct from old.seller_id then
        raise exception 'Only a bundle order participant can cancel it'
          using errcode = '42501';
      end if;
      if (select auth.uid()) = old.seller_id then
        -- A direct client update cannot set these columns (the UPDATE
        -- grant is status-only), so a seller cancel is only possible
        -- through cancel_accepted_bundle_order, which sets both.
        if new.cancellation_reason is null
           or new.cancellation_reason not in ('item_damaged','item_missing','stock_error')
           or new.cancellation_note is null
           or length(btrim(new.cancellation_note)) < 8 then
          raise exception 'Seller cancellation requires a valid reason and an explanation'
            using errcode = '23514';
        end if;
      end if;
    end if;

    -- (c) ACCEPT: whole bundle only; reserve stock line by line.
    if new.status = 'accepted' then
      -- Totals must match the line snapshots (price cannot be edited).
      select coalesce(sum(line_total), 0)::numeric(12,2),
             coalesce(sum(quantity), 0)::int
        into v_subtotal, v_pieces
      from public.bundle_order_items
      where bundle_order_id = old.id;
      if v_subtotal <> old.subtotal or v_pieces <> old.total_pieces then
        raise exception 'Bundle totals do not match its lines' using errcode = '23514';
      end if;

      -- FOR UPDATE on the product row (the same lock the single-order
      -- creation trigger takes) so two competing accepts serialize
      -- and the loser fails out_of_stock instead of over-reserving.
      for v_line in
        select i.product_id, i.variant_id, i.quantity, i.unit_price,
               p.owner_id, p.price as product_price, p.status as product_status
          from public.bundle_order_items i
          join public.products p on p.id = i.product_id
         where i.bundle_order_id = old.id
         -- Canonical lock order (product_id, variant_id) — the SAME
         -- order the creation RPC sorts lines into. created_at
         -- cannot order locks: every line of one bundle is inserted
         -- in a single transaction, and now() is the transaction
         -- start, so all lines share one created_at value and the
         -- order was effectively arbitrary — a deadlock vector when
         -- two bundles sharing products accept concurrently.
         order by i.product_id, i.variant_id nulls last
           for update of p
      loop
        if v_line.owner_id <> new.seller_id then
          raise exception 'All bundle products must belong to the seller'
            using errcode = '23514';
        end if;
        if v_line.unit_price <> v_line.product_price then
          raise exception 'Bundle line price does not match the product price'
            using errcode = '23514';
        end if;
        if v_line.product_status <> 'published' then
          raise exception 'out_of_stock' using errcode = '23514';
        end if;

        if v_line.variant_id is not null then
          update public.product_variants
             set quantity = quantity - v_line.quantity
           where id = v_line.variant_id
             and product_id = v_line.product_id
             and quantity >= v_line.quantity;
          get diagnostics v_rows = row_count;
          if v_rows = 0 then
            raise exception 'out_of_stock' using errcode = '23514';
          end if;
        else
          -- Non-variant listings can hold several identical units
          -- (products.quantity, 20261128214715): decrement and archive
          -- only when the last unit is taken. The conditional UPDATE
          -- is the authoritative reservation — it fails out_of_stock
          -- if the stock moved since creation.
          update public.products
             set quantity = quantity - v_line.quantity,
                 status = case when quantity - v_line.quantity = 0
                               then 'archived' else 'published' end,
                 reserved_by_order_id = case when quantity - v_line.quantity = 0
                                             then new.id else null end
           where id = v_line.product_id
             and owner_id = new.seller_id
             and status = 'published'
             and reserved_by_order_id is null
             and quantity >= v_line.quantity;
          get diagnostics v_rows = row_count;
          if v_rows = 0 then
            raise exception 'out_of_stock' using errcode = '23514';
          end if;
        end if;
      end loop;

      -- Single hold reset for the whole bundle (covers any pending
      -- postponement request; the seller must ask again after accept).
      new.hold_expires_at := now() + interval '24 hours';
      new.postponement_requested_at := null;
      new.postponement_requested_until := null;
      new.postponement_extension_count := 0;
    elsif old.status = 'accepted' and new.status in ('cancelled', 'expired') then
      -- Stock restore, once only (stock_restored_at guard). Terminal
      -- states (cancelled/expired) cannot transition again, so a
      -- double-restore is impossible. Mirrors the current single-order
      -- restore: add back this bundle's deducted quantity even when
      -- a later accepted bundle currently owns the depleted-stock
      -- pointer; publish the returned units and clear that pointer.
      if old.stock_restored_at is null then
        for v_line in
          select product_id, variant_id, quantity
            from public.bundle_order_items
           where bundle_order_id = old.id
           -- Same canonical order as the accept path: the restore
           -- UPDATEs below take row locks, so two concurrent
           -- restores sharing products must lock in the same order.
           order by product_id, variant_id nulls last
        loop
          if v_line.variant_id is not null then
            update public.product_variants
               set quantity = quantity + v_line.quantity
             where id = v_line.variant_id;
          else
            update public.products p
               set quantity = p.quantity + v_line.quantity,
                   status = case
                     when p.reserved_by_order_id = old.id
                       or (p.status = 'archived' and exists (
                         select 1
                           from public.bundle_orders other_order
                           join public.bundle_order_items other_item
                             on other_item.bundle_order_id = other_order.id
                          where other_order.id = p.reserved_by_order_id
                            and other_order.status = 'accepted'
                            and other_order.seller_id = p.owner_id
                            and other_item.product_id = p.id
                            and other_item.variant_id is null
                       ))
                     then 'published' else p.status end,
                   reserved_by_order_id = case
                     when p.reserved_by_order_id = old.id
                       or (p.status = 'archived' and exists (
                         select 1
                           from public.bundle_orders other_order
                           join public.bundle_order_items other_item
                             on other_item.bundle_order_id = other_order.id
                          where other_order.id = p.reserved_by_order_id
                            and other_order.status = 'accepted'
                            and other_order.seller_id = p.owner_id
                            and other_item.product_id = p.id
                            and other_item.variant_id is null
                       ))
                     then null else p.reserved_by_order_id end
             where p.id = v_line.product_id
               and (
                 p.reserved_by_order_id = old.id
                 or (p.status = 'published' and p.reserved_by_order_id is null)
                 or (p.status = 'archived' and exists (
                   select 1
                     from public.bundle_orders other_order
                     join public.bundle_order_items other_item
                       on other_item.bundle_order_id = other_order.id
                    where other_order.id = p.reserved_by_order_id
                      and other_order.status = 'accepted'
                      and other_order.seller_id = p.owner_id
                      and other_item.product_id = p.id
                      and other_item.variant_id is null
                 ))
               );
          end if;
        end loop;
        new.stock_restored_at := now();
      end if;
      new.postponement_requested_at := null;
      new.postponement_requested_until := null;
    elsif old.status = 'accepted' and new.status = 'delivered' then
      -- The bundle is shipped: release the reservation pointer so a
      -- later restore (should it ever run) cannot touch it.
      update public.products
         set reserved_by_order_id = null
       where reserved_by_order_id = old.id
         and id in (select product_id from public.bundle_order_items
                     where bundle_order_id = old.id and variant_id is null);
      new.postponement_requested_at := null;
      new.postponement_requested_until := null;
    end if;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.validate_product_offer_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE
  v_owner_id uuid;
  v_currency text;
  v_product_status text;
  v_audience text;
  v_buyer_gender text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  SELECT p.owner_id, p.currency, p.status, p.audience
    INTO v_owner_id, v_currency, v_product_status, v_audience
  FROM public.products p
  WHERE p.id = NEW.product_id;

  IF NOT FOUND OR v_product_status <> 'published' THEN
    RAISE EXCEPTION 'Product is not available for offers' USING ERRCODE = '23514';
  END IF;

  IF v_owner_id = auth.uid() THEN
    RAISE EXCEPTION 'You cannot make an offer on your own product' USING ERRCODE = '23514';
  END IF;

  -- FIX (2026-12-08): audience restriction. The INSERT policy checks
  -- the same rule; the trigger is the second layer so no caller path
  -- (direct API or a future definer RPC) can create a restricted
  -- offer. Missing gender fails restricted products only.
  SELECT pr.gender INTO v_buyer_gender
  FROM public.profiles pr WHERE pr.id = auth.uid();
  IF NOT (v_audience = 'all'
          OR (v_audience = 'women_only' AND v_buyer_gender = 'female')
          OR (v_audience = 'men_only' AND v_buyer_gender = 'male')) THEN
    RAISE EXCEPTION 'Product is not available for this buyer' USING ERRCODE = '42501';
  END IF;

  NEW.buyer_id := auth.uid();
  NEW.seller_id := v_owner_id;
  NEW.currency := v_currency;
  NEW.status := 'pending';
  NEW.created_at := now();
  NEW.updated_at := now();

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.validate_product_offer_status_transition()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
  IF NEW.status IS DISTINCT FROM OLD.status THEN
    IF NOT (
      OLD.status = 'pending'
      AND NEW.status IN ('accepted', 'rejected', 'withdrawn', 'expired')
    ) THEN
      RAISE EXCEPTION 'Invalid offer status transition: % -> %', OLD.status, NEW.status
        USING ERRCODE = '23514';
    END IF;
  END IF;

  NEW.updated_at := now();
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.validate_product_order_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE
  v_buyer_id uuid;
  v_seller_id uuid;
  v_owner_id uuid;
  v_price numeric;
  v_currency text;
  v_product_status text;
  v_audience text;
  v_buyer_gender text;
  v_has_variants boolean;
  v_product_quantity integer;
  v_reserved_by_order_id uuid;
  v_available integer;
  v_variant_color text;
  v_variant_size text;
  v_offer public.product_offers%ROWTYPE;
  v_auction public.product_auctions%ROWTYPE;
BEGIN
  -- Auction winner orders are created by the SECURITY DEFINER
  -- finalize/buy-now RPCs, including from pg_cron where auth.uid()
  -- is null. Their terms are verified against the ended auction
  -- row below, so no caller can forge price or parties.
  IF auth.uid() IS NULL AND NEW.source_auction_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF NEW.source_auction_id IS NOT NULL THEN
    SELECT * INTO v_auction
    FROM public.product_auctions
    WHERE id = NEW.source_auction_id;
    IF NOT FOUND OR v_auction.status <> 'ended_won'
       OR v_auction.product_id <> NEW.product_id
       OR v_auction.winner_id IS NULL
       OR v_auction.winning_price IS NULL THEN
      RAISE EXCEPTION 'auction_order_not_valid' USING ERRCODE = '42501';
    END IF;
    v_buyer_id := v_auction.winner_id;
    v_seller_id := v_auction.seller_id;
    NEW.quantity := 1;
  ELSIF NEW.source_offer_id IS NOT NULL THEN
    -- Read only to learn the lock key; do not lock the offer before the
    -- advisory lock or this path can deadlock against accept_product_offer.
    SELECT * INTO v_offer
    FROM public.product_offers
    WHERE id = NEW.source_offer_id;

    IF NOT FOUND OR v_offer.status <> 'accepted'
       OR auth.uid() NOT IN (v_offer.buyer_id, v_offer.seller_id)
       OR v_offer.product_id <> NEW.product_id THEN
      RAISE EXCEPTION 'Accepted offer not found or not accessible'
        USING ERRCODE = '42501';
    END IF;
    v_buyer_id := v_offer.buyer_id;
    v_seller_id := v_offer.seller_id;
    NEW.quantity := 1;
  ELSE
    v_buyer_id := auth.uid();
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended(NEW.product_id::text || ':' || v_buyer_id::text, 0)
  );

  -- Serialise against auction creation/approval on this product.
  PERFORM public.auction_product_lock(NEW.product_id);

  IF NEW.source_offer_id IS NOT NULL THEN
    SELECT * INTO v_offer
    FROM public.product_offers
    WHERE id = NEW.source_offer_id
    FOR UPDATE;

    IF NOT FOUND OR v_offer.status <> 'accepted'
       OR auth.uid() NOT IN (v_offer.buyer_id, v_offer.seller_id)
       OR v_offer.product_id <> NEW.product_id THEN
      RAISE EXCEPTION 'Accepted offer not found or not accessible'
        USING ERRCODE = '42501';
    END IF;
    v_buyer_id := v_offer.buyer_id;
    v_seller_id := v_offer.seller_id;
  END IF;

  -- A pending-review or active auction listing can only be bought
  -- by bidding (or buy-now before the first bid); normal orders at
  -- the starting price would sell the item out from under bidders.
  IF NEW.source_auction_id IS NULL AND EXISTS (
    SELECT 1 FROM public.product_auctions a
    WHERE a.product_id = NEW.product_id
      AND a.status IN ('pending_review', 'active')
  ) THEN
    RAISE EXCEPTION 'auction_listing_use_bidding' USING ERRCODE = '23514';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.product_orders o
    WHERE o.product_id = NEW.product_id
      AND o.buyer_id = v_buyer_id
      AND o.status IN ('pending', 'accepted', 'delivered')
  ) THEN
    RAISE EXCEPTION 'An active purchase request already exists for this product'
      USING ERRCODE = '23505';
  END IF;

  SELECT p.owner_id, p.price, p.currency, p.status, p.has_variants,
         p.quantity, p.reserved_by_order_id, p.audience
    INTO v_owner_id, v_price, v_currency, v_product_status, v_has_variants,
         v_product_quantity, v_reserved_by_order_id, v_audience
  FROM public.products p
  WHERE p.id = NEW.product_id
  FOR UPDATE;

  IF NOT FOUND OR v_product_status <> 'published' THEN
    RAISE EXCEPTION 'Product is not available for purchase' USING ERRCODE = '23514';
  END IF;

  -- Recheck under the product row lock (closes the create race).
  IF NEW.source_auction_id IS NULL AND EXISTS (
    SELECT 1 FROM public.product_auctions a
    WHERE a.product_id = NEW.product_id
      AND a.status IN ('pending_review', 'active')
  ) THEN
    RAISE EXCEPTION 'auction_listing_use_bidding' USING ERRCODE = '23514';
  END IF;

  IF v_seller_id IS NOT NULL AND v_seller_id <> v_owner_id THEN
    RAISE EXCEPTION 'Offer seller no longer owns this product' USING ERRCODE = '23514';
  END IF;
  v_seller_id := v_owner_id;

  IF v_buyer_id = v_owner_id THEN
    RAISE EXCEPTION 'You cannot purchase your own product' USING ERRCODE = '23514';
  END IF;

  -- FIX (2026-12-08): audience restriction, checked against the
  -- BUYER (v_buyer_id), not auth.uid() — when the seller accepts an
  -- offer, auth.uid() is the seller but the restricted party is the
  -- buyer. The product row is locked FOR UPDATE above, so audience
  -- cannot change mid-check. Existing orders are untouched: this
  -- fires on INSERT only, so completing an existing order still works
  -- if the seller later changes the audience.
  SELECT pr.gender INTO v_buyer_gender
  FROM public.profiles pr WHERE pr.id = v_buyer_id;
  IF NOT (v_audience = 'all'
          OR (v_audience = 'women_only' AND v_buyer_gender = 'female')
          OR (v_audience = 'men_only' AND v_buyer_gender = 'male'))
     OR v_audience IS NULL
     OR (v_audience <> 'all' AND v_buyer_gender IS NULL) THEN
    RAISE EXCEPTION 'Product is not available for this buyer' USING ERRCODE = '42501';
  END IF;

  IF v_price <= 0 OR v_product_quantity < 1 OR v_reserved_by_order_id IS NOT NULL THEN
    RAISE EXCEPTION 'out_of_stock' USING ERRCODE = '23514';
  END IF;

  IF NEW.source_auction_id IS NOT NULL THEN
    IF v_has_variants THEN
      RAISE EXCEPTION 'auction_single_item_only' USING ERRCODE = '23514';
    END IF;
    NEW.variant_id := NULL;
    NEW.variant_color := NULL;
    NEW.variant_size := NULL;
    NEW.agreed_price := v_auction.winning_price;
    NEW.currency := v_currency;
    -- Auction checkout terms are fixed: winning price only, no
    -- shipping/protection, no offer link, no delivery snapshot.
    NEW.source_offer_id := NULL;
    NEW.fulfillment_method := 'personal_pickup';
    NEW.checkout_payment_method := 'card';
    NEW.buyer_protection_selected := false;
    NEW.protection_fee_cents := 0;
    NEW.shipping_fee_cents := 0;
    NEW.checkout_total_cents := round(v_auction.winning_price * 100)::bigint;
    NEW.pickup_address_snapshot := NULL;
    NEW.delivery_service_area_id := NULL;
    NEW.delivery_address := NULL;
    NEW.delivery_landmark := NULL;
    NEW.delivery_latitude := NULL;
    NEW.delivery_longitude := NULL;
    NEW.delivery_road_distance_km := NULL;
    NEW.protection_status := 'not_selected';
    NEW.cash_collection_status := 'not_applicable';
  ELSIF NEW.source_offer_id IS NOT NULL THEN
    IF v_has_variants THEN
      RAISE EXCEPTION 'Offers are not available for listings with size or color options'
        USING ERRCODE = '23514';
    END IF;
    NEW.variant_id := NULL;
    NEW.variant_color := NULL;
    NEW.variant_size := NULL;
    -- The seller accepts the buyer's original offer; the buyer accepts
    -- the seller's counter-price. Never substitute the counter-price when
    -- the seller is the party accepting.
    IF auth.uid() = v_offer.seller_id THEN
      NEW.agreed_price := v_offer.offered_price;
    ELSIF auth.uid() = v_offer.buyer_id AND v_offer.counter_price IS NOT NULL THEN
      NEW.agreed_price := v_offer.counter_price;
    ELSE
      RAISE EXCEPTION 'The accepting party is not authorized for this offer price'
        USING ERRCODE = '42501';
    END IF;
    NEW.currency := v_offer.currency;
  ELSIF v_has_variants THEN
    IF NEW.variant_id IS NULL OR NEW.quantity < 1 THEN
      RAISE EXCEPTION 'Choose a product variant and quantity' USING ERRCODE = '23514';
    END IF;
    SELECT v.quantity, v.color, v.size
      INTO v_available, v_variant_color, v_variant_size
    FROM public.product_variants v
    WHERE v.id = NEW.variant_id AND v.product_id = NEW.product_id;
    IF NOT FOUND OR NEW.quantity > v_available THEN
      RAISE EXCEPTION 'out_of_stock' USING ERRCODE = '23514';
    END IF;
    NEW.variant_color := v_variant_color;
    NEW.variant_size := v_variant_size;
    NEW.agreed_price := v_price * NEW.quantity;
    NEW.currency := v_currency;
  ELSE
    IF NEW.variant_id IS NOT NULL OR NEW.quantity < 1 OR NEW.quantity > v_product_quantity THEN
      RAISE EXCEPTION 'out_of_stock' USING ERRCODE = '23514';
    END IF;
    NEW.variant_color := NULL;
    NEW.variant_size := NULL;
    NEW.agreed_price := v_price * NEW.quantity;
    NEW.currency := v_currency;
  END IF;

  NEW.buyer_id := v_buyer_id;
  NEW.seller_id := v_seller_id;
  NEW.status := 'pending';
  NEW.created_at := now();
  NEW.updated_at := now();
  NEW.expires_at := now() + interval '48 hours';
  NEW.reminder_sent_at := NULL;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.validate_product_order_status_transition()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_owner_id uuid;
  v_price numeric;
  v_currency text;
  v_product_status text;
  v_has_variants boolean;
  v_product_quantity integer;
  v_expected_price numeric;
  v_offer public.product_offers%ROWTYPE;
  v_auction public.product_auctions%ROWTYPE;
  v_rows integer;
BEGIN
  IF NEW.status IS DISTINCT FROM OLD.status THEN
    IF NOT (
      (OLD.status = 'pending' AND NEW.status IN ('accepted', 'rejected', 'cancelled', 'expired'))
      OR (OLD.status = 'accepted' AND NEW.status IN ('cancelled', 'expired', 'delivered'))
      OR (OLD.status = 'delivered' AND NEW.status = 'completed')
    ) THEN
      RAISE EXCEPTION 'Invalid purchase-order status transition: % -> %', OLD.status, NEW.status
        USING ERRCODE = '23514';
    END IF;

    IF NEW.status = 'accepted' THEN
      SELECT p.owner_id, p.price, p.currency, p.status, p.has_variants, p.quantity
        INTO v_owner_id, v_price, v_currency, v_product_status, v_has_variants, v_product_quantity
      FROM public.products p
      WHERE p.id = NEW.product_id
      FOR UPDATE;

      IF NEW.source_auction_id IS NOT NULL THEN
        SELECT * INTO v_auction
        FROM public.product_auctions
        WHERE id = NEW.source_auction_id AND status = 'ended_won';
        IF NOT FOUND OR v_auction.product_id <> NEW.product_id
           OR v_auction.winner_id <> NEW.buyer_id
           OR v_auction.seller_id <> NEW.seller_id THEN
          RAISE EXCEPTION 'auction_order_not_valid' USING ERRCODE = '23514';
        END IF;
        v_expected_price := v_auction.winning_price;
      ELSIF NEW.source_offer_id IS NULL THEN
        v_expected_price := v_price * NEW.quantity;
      ELSE
        SELECT * INTO v_offer
        FROM public.product_offers
        WHERE id = NEW.source_offer_id AND status = 'accepted';
        IF NOT FOUND OR v_offer.product_id <> NEW.product_id
           OR v_offer.buyer_id <> NEW.buyer_id OR v_offer.seller_id <> NEW.seller_id THEN
          RAISE EXCEPTION 'Accepted offer no longer matches this order' USING ERRCODE = '23514';
        END IF;
        IF auth.uid() = v_offer.seller_id THEN
          v_expected_price := v_offer.offered_price;
        ELSIF auth.uid() = v_offer.buyer_id AND v_offer.counter_price IS NOT NULL THEN
          v_expected_price := v_offer.counter_price;
        ELSE
          RAISE EXCEPTION 'The accepting party is not authorized for this offer price'
            USING ERRCODE = '42501';
        END IF;
      END IF;

      IF v_owner_id IS NULL OR v_product_status <> 'published' OR v_owner_id <> NEW.seller_id
        OR v_expected_price <> NEW.agreed_price OR v_currency <> NEW.currency
        OR v_has_variants <> (NEW.variant_id IS NOT NULL) THEN
        RAISE EXCEPTION 'The product price or availability changed; refresh the listing before accepting'
          USING ERRCODE = '23514';
      END IF;

      IF NEW.variant_id IS NOT NULL THEN
        UPDATE public.product_variants
        SET quantity = quantity - NEW.quantity
        WHERE id = NEW.variant_id AND product_id = NEW.product_id
          AND quantity >= NEW.quantity;
        GET DIAGNOSTICS v_rows = ROW_COUNT;
        IF v_rows = 0 THEN RAISE EXCEPTION 'out_of_stock' USING ERRCODE = '23514'; END IF;
      ELSE
        UPDATE public.products
        SET quantity = quantity - NEW.quantity,
            status = CASE WHEN quantity - NEW.quantity = 0 THEN 'archived' ELSE 'published' END,
            reserved_by_order_id = CASE WHEN quantity - NEW.quantity = 0 THEN NEW.id ELSE NULL END
        WHERE id = NEW.product_id AND owner_id = NEW.seller_id
          AND status = 'published' AND reserved_by_order_id IS NULL
          AND quantity >= NEW.quantity;
        GET DIAGNOSTICS v_rows = ROW_COUNT;
        IF v_rows = 0 THEN RAISE EXCEPTION 'out_of_stock' USING ERRCODE = '23514'; END IF;
      END IF;

      NEW.hold_expires_at := now() + interval '24 hours';
      NEW.postponement_requested_at := NULL;
      NEW.postponement_requested_until := NULL;
      NEW.postponement_extension_count := 0;
      NEW.stock_restored_at := NULL;
      NEW.cancellation_reason := NULL;
      NEW.cancellation_note := NULL;

    ELSIF OLD.status = 'accepted' AND NEW.status IN ('cancelled', 'expired') THEN
      -- A paid order is never cancelled/expired through this path;
      -- refunds are a separate, explicit process.
      IF OLD.payment_status = 'paid' THEN
        RAISE EXCEPTION 'paid_order_cannot_be_cancelled' USING ERRCODE = '23514';
      END IF;
      IF OLD.stock_restored_at IS NULL THEN
        IF OLD.variant_id IS NOT NULL THEN
          UPDATE public.product_variants
          SET quantity = quantity + OLD.quantity
          WHERE id = OLD.variant_id AND product_id = OLD.product_id;
        ELSE
          UPDATE public.products
          SET quantity = quantity + OLD.quantity,
              status = CASE WHEN reserved_by_order_id = OLD.id THEN 'published' ELSE status END,
              reserved_by_order_id = CASE WHEN reserved_by_order_id = OLD.id THEN NULL ELSE reserved_by_order_id END
          WHERE id = OLD.product_id
            AND (reserved_by_order_id = OLD.id OR (status = 'published' AND reserved_by_order_id IS NULL));
        END IF;
        NEW.stock_restored_at := now();
      END IF;
      NEW.postponement_requested_at := NULL;
      NEW.postponement_requested_until := NULL;

    ELSIF OLD.status = 'accepted' AND NEW.status = 'delivered' THEN
      IF OLD.variant_id IS NULL THEN
        UPDATE public.products
        SET reserved_by_order_id = NULL
        WHERE id = OLD.product_id AND reserved_by_order_id = OLD.id;
      END IF;
      NEW.postponement_requested_at := NULL;
      NEW.postponement_requested_until := NULL;
    END IF;
  END IF;

  NEW.updated_at := now();
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.validate_product_service_area()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
BEGIN
  IF TG_OP = 'UPDATE'
     AND NEW.service_area_id IS NOT DISTINCT FROM OLD.service_area_id THEN
    RETURN NEW;
  END IF;

  IF NEW.service_area_id IS NOT NULL
     AND NOT EXISTS (
       SELECT 1
       FROM public.service_areas sa
       WHERE sa.id = NEW.service_area_id
         AND sa.is_active = true
     ) THEN
    RAISE EXCEPTION 'Selected service area is not active'
      USING ERRCODE = '23514';
  END IF;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.withdraw_marketing_consent()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_user uuid := auth.uid();
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  update public.user_consents
     set withdrawn_at = now()
   where user_id = v_user and consent_type = 'marketing' and withdrawn_at is null;
end;
$function$;

set check_function_bodies = on;

-- ============================================================
-- Constraints (primary/unique/check ثم foreign keys)
-- ============================================================

alter table public."account_deletion_requests" add constraint "account_deletion_requests_pkey" PRIMARY KEY (id);
alter table public."account_roles" add constraint "account_roles_pkey" PRIMARY KEY (id);
alter table public."admin_accounts" add constraint "admin_accounts_pkey" PRIMARY KEY (user_id);
alter table public."admin_actions" add constraint "admin_actions_pkey" PRIMARY KEY (id);
alter table public."admin_user_data_access_log" add constraint "admin_user_data_access_log_pkey" PRIMARY KEY (id);
alter table public."ai_model_pricing" add constraint "ai_model_pricing_pkey" PRIMARY KEY (model);
alter table public."ai_usage_events" add constraint "ai_usage_events_pkey" PRIMARY KEY (id);
alter table public."ai_usage_limits" add constraint "ai_usage_limits_pkey" PRIMARY KEY (service_key);
alter table public."ai_usage_settings" add constraint "ai_usage_settings_pkey" PRIMARY KEY (id);
alter table public."auction_audit_log" add constraint "auction_audit_log_pkey" PRIMARY KEY (id);
alter table public."auction_bids" add constraint "auction_bids_pkey" PRIMARY KEY (id);
alter table public."auction_settings" add constraint "auction_settings_pkey" PRIMARY KEY (id);
alter table public."auction_watches" add constraint "auction_watches_pkey" PRIMARY KEY (user_id, auction_id);
alter table public."bundle_order_items" add constraint "bundle_order_items_pkey" PRIMARY KEY (id);
alter table public."bundle_orders" add constraint "bundle_orders_pkey" PRIMARY KEY (id);
alter table public."buyer_protection_claims" add constraint "buyer_protection_claims_pkey" PRIMARY KEY (id);
alter table public."cart_items" add constraint "cart_items_pkey" PRIMARY KEY (id);
alter table public."categories" add constraint "categories_pkey" PRIMARY KEY (id);
alter table public."conversations" add constraint "conversations_pkey" PRIMARY KEY (id);
alter table public."device_tokens" add constraint "device_tokens_pkey" PRIMARY KEY (id);
alter table public."favorites" add constraint "favorites_pkey" PRIMARY KEY (id);
alter table public."gender_change_requests" add constraint "gender_change_requests_pkey" PRIMARY KEY (id);
alter table public."hidden_finished_transactions" add constraint "hidden_finished_transactions_pkey" PRIMARY KEY (user_id, transaction_kind, transaction_id);
alter table public."member_public_profiles" add constraint "member_public_profiles_pkey" PRIMARY KEY (id);
alter table public."messages" add constraint "messages_pkey" PRIMARY KEY (id);
alter table public."notifications" add constraint "notifications_pkey" PRIMARY KEY (id);
alter table public."payment_webhook_events" add constraint "payment_webhook_events_pkey" PRIMARY KEY (id);
alter table public."payments" add constraint "payments_pkey" PRIMARY KEY (id);
alter table public."paymob_webhook_events" add constraint "paymob_webhook_events_pkey" PRIMARY KEY (id);
alter table public."pro_seller_requests" add constraint "pro_seller_requests_pkey" PRIMARY KEY (id);
alter table public."product_auctions" add constraint "product_auctions_pkey" PRIMARY KEY (id);
alter table public."product_images" add constraint "product_images_pkey" PRIMARY KEY (id);
alter table public."product_moderation" add constraint "product_moderation_pkey" PRIMARY KEY (id);
alter table public."product_offers" add constraint "product_offers_pkey" PRIMARY KEY (id);
alter table public."product_orders" add constraint "product_orders_pkey" PRIMARY KEY (id);
alter table public."product_pickup_points" add constraint "product_pickup_points_pkey" PRIMARY KEY (product_id);
alter table public."product_variants" add constraint "product_variants_pkey" PRIMARY KEY (id);
alter table public."products" add constraint "products_pkey" PRIMARY KEY (id);
alter table public."profiles" add constraint "profiles_pkey" PRIMARY KEY (id);
alter table public."push_notification_deliveries" add constraint "push_notification_deliveries_pkey" PRIMARY KEY (notification_id, device_token_id);
alter table public."saved_searches" add constraint "saved_searches_pkey" PRIMARY KEY (id);
alter table public."search_synonyms" add constraint "search_synonyms_pkey" PRIMARY KEY (id);
alter table public."seller_bundle_tiers" add constraint "seller_bundle_tiers_pkey" PRIMARY KEY (id);
alter table public."seller_follows" add constraint "seller_follows_pkey" PRIMARY KEY (follower_id, seller_id);
alter table public."seller_invites" add constraint "seller_invites_pkey" PRIMARY KEY (id);
alter table public."seller_phone_badge_status" add constraint "seller_phone_badge_status_pkey" PRIMARY KEY (seller_id);
alter table public."seller_pickup_addresses" add constraint "seller_pickup_addresses_pkey" PRIMARY KEY (user_id);
alter table public."seller_public_locations" add constraint "seller_public_locations_pkey" PRIMARY KEY (seller_id);
alter table public."seller_reviews" add constraint "seller_reviews_pkey" PRIMARY KEY (id);
alter table public."seller_settlements" add constraint "seller_settlements_pkey" PRIMARY KEY (id);
alter table public."seller_verifications" add constraint "seller_verifications_pkey" PRIMARY KEY (id);
alter table public."service_areas" add constraint "service_areas_pkey" PRIMARY KEY (id);
alter table public."stores" add constraint "stores_pkey" PRIMARY KEY (id);
alter table public."user_blocks" add constraint "user_blocks_pkey" PRIMARY KEY (blocker_id, blocked_id);
alter table public."user_consents" add constraint "user_consents_pkey" PRIMARY KEY (id);
alter table public."user_reports" add constraint "user_reports_pkey" PRIMARY KEY (id);
alter table public."account_roles" add constraint "account_roles_user_id_role_key" UNIQUE (user_id, role);
alter table public."ai_usage_events" add constraint "ai_usage_events_user_id_service_key_request_id_attempt_no_key" UNIQUE (user_id, service_key, request_id, attempt_no);
alter table public."buyer_protection_claims" add constraint "buyer_protection_claims_one_per_order" UNIQUE (order_id);
alter table public."categories" add constraint "categories_slug_key" UNIQUE (slug);
alter table public."conversations" add constraint "conversations_unique_product_pair" UNIQUE (product_id, buyer_id, seller_id);
alter table public."device_tokens" add constraint "device_tokens_token_key" UNIQUE (token);
alter table public."favorites" add constraint "favorites_user_product_unique" UNIQUE (user_id, product_id);
alter table public."notifications" add constraint "notifications_event_key_key" UNIQUE (event_key);
alter table public."payment_webhook_events" add constraint "payment_webhook_events_event_id_unique" UNIQUE (provider, event_id);
alter table public."payments" add constraint "payments_merchant_order_id_key" UNIQUE (merchant_order_id);
alter table public."payments" add constraint "payments_paymob_transaction_id_key" UNIQUE (paymob_transaction_id);
alter table public."product_images" add constraint "product_images_storage_path_key" UNIQUE (storage_path);
alter table public."product_moderation" add constraint "product_moderation_product_id_key" UNIQUE (product_id);
alter table public."product_variants" add constraint "product_variants_id_product_unique" UNIQUE (id, product_id);
alter table public."seller_bundle_tiers" add constraint "seller_bundle_tiers_unique_threshold" UNIQUE (seller_id, min_items);
alter table public."seller_invites" add constraint "seller_invites_token_hash_key" UNIQUE (token_hash);
alter table public."seller_reviews" add constraint "seller_reviews_order_id_key" UNIQUE (order_id);
alter table public."seller_settlements" add constraint "seller_settlements_order_id_key" UNIQUE (order_id);
alter table public."stores" add constraint "stores_owner_id_key" UNIQUE (owner_id);
alter table public."account_deletion_requests" add constraint "account_deletion_requests_status_check" CHECK ((status = ANY (ARRAY['pending'::text, 'processing'::text, 'completed'::text, 'rejected'::text])));
alter table public."account_roles" add constraint "account_roles_role_check" CHECK ((role = ANY (ARRAY['buyer'::text, 'pro_seller'::text])));
alter table public."admin_user_data_access_log" add constraint "admin_user_data_access_log_action_check" CHECK ((action = ANY (ARRAY['view'::text, 'export'::text])));
alter table public."admin_user_data_access_log" add constraint "admin_user_data_access_log_reason_check" CHECK (((char_length(btrim(reason)) >= 3) AND (char_length(btrim(reason)) <= 500)));
alter table public."ai_model_pricing" add constraint "ai_model_pricing_nonnegative" CHECK ((((input_cost_per_million_usd IS NULL) OR (input_cost_per_million_usd >= (0)::numeric)) AND ((output_cost_per_million_usd IS NULL) OR (output_cost_per_million_usd >= (0)::numeric))));
alter table public."ai_model_pricing" add constraint "ai_model_pricing_scheduled_nonnegative" CHECK ((((scheduled_input_cost_per_million_usd IS NULL) OR (scheduled_input_cost_per_million_usd >= (0)::numeric)) AND ((scheduled_output_cost_per_million_usd IS NULL) OR (scheduled_output_cost_per_million_usd >= (0)::numeric))));
alter table public."ai_usage_events" add constraint "ai_usage_events_attempt_no_check" CHECK (((attempt_no >= 1) AND (attempt_no <= 20)));
alter table public."ai_usage_events" add constraint "ai_usage_events_model_check" CHECK ((model = ANY (ARRAY['gemini-3.8-flash'::text, 'gemini-3.5-flash-lite'::text])));
alter table public."ai_usage_events" add constraint "ai_usage_events_service_key_check" CHECK ((service_key = ANY (ARRAY['product_suggestions'::text, 'image_review'::text, 'image_search'::text])));
alter table public."ai_usage_events" add constraint "ai_usage_events_tier_check" CHECK ((tier = ANY (ARRAY['individual'::text, 'pro_seller'::text])));
alter table public."ai_usage_events" add constraint "ai_usage_events_tokens_nonnegative" CHECK ((((input_tokens IS NULL) OR (input_tokens >= 0)) AND ((output_tokens IS NULL) OR (output_tokens >= 0))));
alter table public."ai_usage_limits" add constraint "ai_usage_limits_individual_daily_limit_check" CHECK (((individual_daily_limit >= 1) AND (individual_daily_limit <= 10000)));
alter table public."ai_usage_limits" add constraint "ai_usage_limits_pro_seller_daily_limit_check" CHECK (((pro_seller_daily_limit >= 1) AND (pro_seller_daily_limit <= 20000)));
alter table public."ai_usage_limits" add constraint "ai_usage_limits_requests_per_minute_check" CHECK (((requests_per_minute >= 1) AND (requests_per_minute <= 60)));
alter table public."ai_usage_limits" add constraint "ai_usage_limits_service_key_check" CHECK ((service_key = ANY (ARRAY['product_suggestions'::text, 'image_review'::text, 'image_search'::text])));
alter table public."ai_usage_settings" add constraint "ai_usage_settings_budget_nonnegative" CHECK (((monthly_budget_usd IS NULL) OR (monthly_budget_usd >= (0)::numeric)));
alter table public."ai_usage_settings" add constraint "ai_usage_settings_id_check" CHECK ((id = 1));
alter table public."auction_audit_log" add constraint "auction_audit_log_action_check" CHECK ((action = ANY (ARRAY['submitted'::text, 'approved'::text, 'rejected'::text, 'status_changed'::text, 'review_setting_changed'::text])));
alter table public."auction_bids" add constraint "auction_bids_amount_check" CHECK ((amount > (0)::numeric));
alter table public."auction_settings" add constraint "auction_settings_id_check" CHECK (id);
alter table public."bundle_order_items" add constraint "bundle_order_items_quantity_check" CHECK (((quantity >= 1) AND (quantity <= 99)));
alter table public."bundle_order_items" add constraint "bundle_order_items_unit_price_check" CHECK ((unit_price > (0)::numeric));
alter table public."bundle_orders" add constraint "bundle_orders_currency_check" CHECK ((currency ~ '^[A-Z]{3}$'::text));
alter table public."bundle_orders" add constraint "bundle_orders_delivery_snapshot_check" CHECK ((((delivery_service_area_id IS NULL) AND (delivery_address IS NULL) AND (delivery_latitude IS NULL) AND (delivery_longitude IS NULL) AND (delivery_road_distance_km IS NULL)) OR ((delivery_service_area_id IS NOT NULL) AND (delivery_address IS NOT NULL) AND ((char_length(btrim(delivery_address)) >= 5) AND (char_length(btrim(delivery_address)) <= 500)) AND (delivery_latitude IS NOT NULL) AND ((delivery_latitude >= ('-90'::integer)::double precision) AND (delivery_latitude <= (90)::double precision)) AND (delivery_longitude IS NOT NULL) AND ((delivery_longitude >= ('-180'::integer)::double precision) AND (delivery_longitude <= (180)::double precision)) AND (delivery_road_distance_km IS NOT NULL) AND (delivery_road_distance_km > (0)::numeric))));
alter table public."bundle_orders" add constraint "bundle_orders_discount_amount_check" CHECK ((discount_amount >= (0)::numeric));
alter table public."bundle_orders" add constraint "bundle_orders_discount_percent_check" CHECK (((discount_percent >= (0)::numeric) AND (discount_percent <= (50)::numeric)));
alter table public."bundle_orders" add constraint "bundle_orders_distinct_parties" CHECK ((buyer_id <> seller_id));
alter table public."bundle_orders" add constraint "bundle_orders_status_check" CHECK ((status = ANY (ARRAY['pending'::text, 'accepted'::text, 'rejected'::text, 'cancelled'::text, 'completed'::text, 'expired'::text, 'delivered'::text])));
alter table public."bundle_orders" add constraint "bundle_orders_subtotal_check" CHECK ((subtotal > (0)::numeric));
alter table public."bundle_orders" add constraint "bundle_orders_total_pieces_check" CHECK (((total_pieces >= 2) AND (total_pieces <= 99)));
alter table public."bundle_orders" add constraint "bundle_orders_total_price_check" CHECK ((total_price > (0)::numeric));
alter table public."bundle_orders" add constraint "bundle_orders_totals_check" CHECK (((total_price = (subtotal - discount_amount)) AND (discount_amount >= (0)::numeric) AND (discount_amount <= subtotal)));
alter table public."buyer_protection_claims" add constraint "buyer_protection_claims_description_check" CHECK (((length(TRIM(BOTH FROM description)) >= 10) AND (length(TRIM(BOTH FROM description)) <= 4000)));
alter table public."buyer_protection_claims" add constraint "buyer_protection_claims_reason_check" CHECK ((reason = ANY (ARRAY['not_as_photographed'::text, 'quality_mismatch'::text, 'agreement_mismatch'::text, 'other'::text])));
alter table public."buyer_protection_claims" add constraint "buyer_protection_claims_return_shipping_fee_cents_check" CHECK ((return_shipping_fee_cents >= 0));
alter table public."buyer_protection_claims" add constraint "buyer_protection_claims_return_shipping_payer_check" CHECK ((return_shipping_payer = ANY (ARRAY['seller'::text, 'buyer'::text, 'kenza'::text, 'not_applicable'::text])));
alter table public."buyer_protection_claims" add constraint "buyer_protection_claims_status_check" CHECK ((status = ANY (ARRAY['open'::text, 'under_review'::text, 'upheld'::text, 'rejected'::text, 'resolved'::text])));
alter table public."cart_items" add constraint "cart_items_quantity_check" CHECK ((quantity > 0));
alter table public."categories" add constraint "categories_name_ar_not_blank" CHECK ((length(TRIM(BOTH FROM name_ar)) > 0));
alter table public."categories" add constraint "categories_name_en_not_blank" CHECK ((length(TRIM(BOTH FROM name_en)) > 0));
alter table public."categories" add constraint "categories_name_fr_not_blank" CHECK ((btrim(name_fr) <> ''::text));
alter table public."categories" add constraint "categories_names_all_languages_not_blank" CHECK (((btrim(name_ar) <> ''::text) AND (btrim(name_en) <> ''::text) AND (btrim(name_fr) <> ''::text)));
alter table public."categories" add constraint "categories_slug_not_blank" CHECK ((length(TRIM(BOTH FROM slug)) > 0));
alter table public."conversations" add constraint "conversations_distinct_parties" CHECK ((buyer_id <> seller_id));
alter table public."device_tokens" add constraint "device_tokens_platform_check" CHECK ((platform = ANY (ARRAY['android'::text, 'ios'::text])));
alter table public."gender_change_requests" add constraint "gender_change_must_differ" CHECK ((current_gender <> requested_gender));
alter table public."gender_change_requests" add constraint "gender_change_requests_current_gender_check" CHECK ((current_gender = ANY (ARRAY['male'::text, 'female'::text])));
alter table public."gender_change_requests" add constraint "gender_change_requests_requested_gender_check" CHECK ((requested_gender = ANY (ARRAY['male'::text, 'female'::text])));
alter table public."gender_change_requests" add constraint "gender_change_requests_status_check" CHECK ((status = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text])));
alter table public."hidden_finished_transactions" add constraint "hidden_finished_transactions_transaction_kind_check" CHECK ((transaction_kind = ANY (ARRAY['offer'::text, 'order'::text, 'bundle'::text])));
alter table public."messages" add constraint "messages_body_check" CHECK (((length(TRIM(BOTH FROM body)) >= 1) AND (length(TRIM(BOTH FROM body)) <= 4000)));
alter table public."messages" add constraint "messages_body_or_image" CHECK (((char_length(TRIM(BOTH FROM body)) > 0) OR (image_storage_path IS NOT NULL)));
alter table public."messages" add constraint "messages_image_storage_path_check" CHECK (((image_storage_path IS NULL) OR ((char_length(image_storage_path) >= 1) AND (char_length(image_storage_path) <= 500))));
alter table public."notifications" add constraint "notifications_type_check" CHECK ((type = ANY (ARRAY['new_message'::text, 'new_offer'::text, 'offer_accepted'::text, 'offer_rejected'::text, 'new_order'::text, 'order_accepted'::text, 'order_rejected'::text, 'order_updated'::text, 'order_reminder'::text, 'order_expired'::text, 'order_delivered'::text, 'order_completed'::text, 'bundle_order_reminder'::text, 'product_published'::text, 'product_rejected'::text, 'new_product_from_seller'::text, 'auction_outbid'::text, 'auction_won'::text, 'auction_sold'::text, 'auction_lost'::text, 'auction_no_sale'::text, 'auction_ended'::text, 'auction_ending_soon'::text, 'auction_payment_deadline'::text, 'auction_approved'::text, 'auction_rejected'::text])));
alter table public."payment_webhook_events" add constraint "payment_webhook_events_processing_outcome_check" CHECK ((processing_outcome = ANY (ARRAY['pending'::text, 'applied'::text, 'duplicate_ignored'::text, 'failed'::text, 'needs_review'::text])));
alter table public."payment_webhook_events" add constraint "payment_webhook_events_provider_check" CHECK ((provider = ANY (ARRAY['paymob'::text, 'kashier'::text])));
alter table public."payments" add constraint "payments_amount_positive_check" CHECK ((amount_cents > 0));
alter table public."payments" add constraint "payments_amount_sum_check" CHECK ((amount_cents = ((product_price_cents + fee_cents) + delivery_fee_cents)));
alter table public."payments" add constraint "payments_creation_ids_check" CHECK ((((creation_state = 'confirmed'::text) AND (provider_payment_intent_id IS NOT NULL) AND (provider_order_id IS NOT NULL) AND (provider_integration_id IS NOT NULL)) OR ((creation_state <> 'confirmed'::text) AND (provider_payment_intent_id IS NULL) AND (provider_order_id IS NULL) AND (provider_integration_id IS NULL))));
alter table public."payments" add constraint "payments_creation_state_check" CHECK ((creation_state = ANY (ARRAY['not_attempted'::text, 'confirmed'::text, 'failed'::text, 'unknown'::text])));
alter table public."payments" add constraint "payments_currency_check" CHECK ((currency = 'EGP'::text));
alter table public."payments" add constraint "payments_fee_formula_check" CHECK ((fee_cents =
CASE
    WHEN buyer_protection_selected THEN (((product_price_cents * 8) + 50) / 100)
    ELSE (0)::bigint
END));
alter table public."payments" add constraint "payments_fee_percent_check" CHECK ((fee_percent =
CASE
    WHEN buyer_protection_selected THEN 8
    ELSE 0
END));
alter table public."payments" add constraint "payments_method_check" CHECK ((payment_method = ANY (ARRAY['card'::text, 'wallet'::text, 'instapay'::text])));
alter table public."payments" add constraint "payments_paid_at_consistency_check" CHECK ((((status = ANY (ARRAY['paid'::text, 'refund_required'::text, 'refunded'::text])) AND (paid_at IS NOT NULL)) OR ((status = ANY (ARRAY['pending'::text, 'authorized'::text, 'failed'::text, 'expired'::text, 'void_required'::text, 'voided'::text])) AND (paid_at IS NULL))));
alter table public."payments" add constraint "payments_price_positive_check" CHECK ((product_price_cents > 0));
alter table public."payments" add constraint "payments_provider_check" CHECK ((provider = ANY (ARRAY['paymob'::text, 'kashier'::text])));
alter table public."payments" add constraint "payments_status_check" CHECK ((status = ANY (ARRAY['pending'::text, 'authorized'::text, 'paid'::text, 'failed'::text, 'expired'::text, 'refund_required'::text, 'void_required'::text, 'refunded'::text, 'voided'::text])));
alter table public."payments" add constraint "payments_transaction_id_consistency_check" CHECK ((((status = ANY (ARRAY['paid'::text, 'authorized'::text, 'refund_required'::text, 'void_required'::text, 'refunded'::text, 'voided'::text])) AND (provider_transaction_id IS NOT NULL)) OR ((status = 'pending'::text) AND (provider_transaction_id IS NULL)) OR (status = ANY (ARRAY['failed'::text, 'expired'::text]))));
alter table public."paymob_webhook_events" add constraint "paymob_webhook_events_kind_check" CHECK ((event_kind = ANY (ARRAY['payment_success'::text, 'payment_failed'::text, 'capture'::text, 'refund'::text, 'void'::text, 'auth'::text])));
alter table public."paymob_webhook_events" add constraint "paymob_webhook_events_outcome_check" CHECK ((processing_outcome = ANY (ARRAY['pending'::text, 'applied'::text, 'duplicate_ignored'::text, 'failed'::text, 'needs_review'::text])));
alter table public."pro_seller_requests" add constraint "pro_seller_request_review_consistency" CHECK ((((status = 'pending'::text) AND (reviewed_by IS NULL) AND (reviewed_at IS NULL)) OR ((status <> 'pending'::text) AND (reviewed_by IS NOT NULL) AND (reviewed_at IS NOT NULL))));
alter table public."pro_seller_requests" add constraint "pro_seller_requests_admin_note_check" CHECK (((admin_note IS NULL) OR (char_length(btrim(admin_note)) <= 1000)));
alter table public."pro_seller_requests" add constraint "pro_seller_requests_requested_store_name_check" CHECK (((char_length(btrim(requested_store_name)) >= 2) AND (char_length(btrim(requested_store_name)) <= 100)));
alter table public."pro_seller_requests" add constraint "pro_seller_requests_status_check" CHECK ((status = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text, 'withdrawn'::text])));
alter table public."pro_seller_requests" add constraint "pro_seller_requests_store_description_check" CHECK (((store_description IS NULL) OR (char_length(btrim(store_description)) <= 1000)));
alter table public."pro_seller_requests" add constraint "pro_seller_requests_store_type_check" CHECK ((store_type = ANY (ARRAY['wekala_markets'::text, 'social_stores'::text, 'kenza_stock'::text, 'local_brands'::text, 'wekala_corner'::text, 'online_store'::text, 'individual_seller'::text, 'physical_shop'::text])));
alter table public."product_auctions" add constraint "product_auctions_bid_count_check" CHECK ((bid_count >= 0));
alter table public."product_auctions" add constraint "product_auctions_bid_increment_check" CHECK (((bid_increment IS NULL) OR (bid_increment > (0)::numeric)));
alter table public."product_auctions" add constraint "product_auctions_check" CHECK (((reserve_price IS NULL) OR (reserve_price >= starting_price)));
alter table public."product_auctions" add constraint "product_auctions_check1" CHECK (((buy_now_price IS NULL) OR ((buy_now_price > starting_price) AND ((reserve_price IS NULL) OR (buy_now_price >= reserve_price)))));
alter table public."product_auctions" add constraint "product_auctions_check2" CHECK ((ends_at > starts_at));
alter table public."product_auctions" add constraint "product_auctions_check3" CHECK (((status <> 'ended_won'::text) OR ((winner_id IS NOT NULL) AND (winning_price IS NOT NULL))));
alter table public."product_auctions" add constraint "product_auctions_extension_count_check" CHECK ((extension_count >= 0));
alter table public."product_auctions" add constraint "product_auctions_starting_price_check" CHECK ((starting_price > (0)::numeric));
alter table public."product_auctions" add constraint "product_auctions_status_check" CHECK ((status = ANY (ARRAY['pending_review'::text, 'active'::text, 'ended_won'::text, 'ended_no_sale'::text, 'ended_unpaid'::text, 'cancelled'::text, 'rejected'::text])));
alter table public."product_auctions" add constraint "product_auctions_winning_price_check" CHECK (((winning_price IS NULL) OR (winning_price > (0)::numeric)));
alter table public."product_images" add constraint "product_images_storage_path_not_blank" CHECK ((length(TRIM(BOTH FROM storage_path)) > 0));
alter table public."product_moderation" add constraint "product_moderation_status_check" CHECK ((status = ANY (ARRAY['pending'::text, 'processing'::text, 'approved'::text, 'rejected'::text, 'review_required'::text])));
alter table public."product_offers" add constraint "product_offers_counter_message_length_check" CHECK (((counter_message IS NULL) OR (char_length(counter_message) <= 500)));
alter table public."product_offers" add constraint "product_offers_counter_price_positive" CHECK (((counter_price IS NULL) OR (counter_price > (0)::numeric)));
alter table public."product_offers" add constraint "product_offers_currency_check" CHECK ((currency ~ '^[A-Z]{3}$'::text));
alter table public."product_offers" add constraint "product_offers_delivery_snapshot_check" CHECK ((((delivery_service_area_id IS NULL) AND (delivery_address IS NULL) AND (delivery_latitude IS NULL) AND (delivery_longitude IS NULL) AND (delivery_road_distance_km IS NULL)) OR ((delivery_service_area_id IS NOT NULL) AND (delivery_address IS NOT NULL) AND ((char_length(btrim(delivery_address)) >= 5) AND (char_length(btrim(delivery_address)) <= 500)) AND (delivery_latitude IS NOT NULL) AND ((delivery_latitude >= ('-90'::integer)::double precision) AND (delivery_latitude <= (90)::double precision)) AND (delivery_longitude IS NOT NULL) AND ((delivery_longitude >= ('-180'::integer)::double precision) AND (delivery_longitude <= (180)::double precision)) AND (delivery_road_distance_km IS NOT NULL) AND (delivery_road_distance_km > (0)::numeric))));
alter table public."product_offers" add constraint "product_offers_distinct_parties" CHECK ((buyer_id <> seller_id));
alter table public."product_offers" add constraint "product_offers_offered_price_check" CHECK ((offered_price > (0)::numeric));
alter table public."product_offers" add constraint "product_offers_status_check" CHECK ((status = ANY (ARRAY['pending'::text, 'accepted'::text, 'rejected'::text, 'withdrawn'::text, 'expired'::text])));
alter table public."product_orders" add constraint "product_orders_agreed_price_check" CHECK ((agreed_price > (0)::numeric));
alter table public."product_orders" add constraint "product_orders_cash_collection_status_check" CHECK ((cash_collection_status = ANY (ARRAY['not_applicable'::text, 'pending'::text, 'collected'::text, 'failed'::text])));
alter table public."product_orders" add constraint "product_orders_checkout_payment_method_check" CHECK (((checkout_payment_method IS NULL) OR (checkout_payment_method = ANY (ARRAY['card'::text, 'wallet'::text, 'instapay'::text, 'cash_on_delivery'::text, 'offline'::text]))));
alter table public."product_orders" add constraint "product_orders_currency_check" CHECK ((currency ~ '^[A-Z]{3}$'::text));
alter table public."product_orders" add constraint "product_orders_delivery_snapshot_check" CHECK ((((delivery_service_area_id IS NULL) AND (delivery_address IS NULL) AND (delivery_latitude IS NULL) AND (delivery_longitude IS NULL) AND (delivery_road_distance_km IS NULL)) OR ((delivery_service_area_id IS NOT NULL) AND (delivery_address IS NOT NULL) AND ((char_length(btrim(delivery_address)) >= 5) AND (char_length(btrim(delivery_address)) <= 500)) AND (delivery_latitude IS NOT NULL) AND ((delivery_latitude >= ('-90'::integer)::double precision) AND (delivery_latitude <= (90)::double precision)) AND (delivery_longitude IS NOT NULL) AND ((delivery_longitude >= ('-180'::integer)::double precision) AND (delivery_longitude <= (180)::double precision)) AND (delivery_road_distance_km IS NOT NULL) AND (delivery_road_distance_km > (0)::numeric))));
alter table public."product_orders" add constraint "product_orders_distinct_parties" CHECK ((buyer_id <> seller_id));
alter table public."product_orders" add constraint "product_orders_fulfillment_method_check" CHECK ((fulfillment_method = ANY (ARRAY['kenza_shipping'::text, 'cash_on_delivery'::text, 'personal_pickup'::text])));
alter table public."product_orders" add constraint "product_orders_payment_status_check" CHECK ((payment_status = ANY (ARRAY['unpaid'::text, 'paid'::text, 'refunded'::text])));
alter table public."product_orders" add constraint "product_orders_protection_fee_check" CHECK (((buyer_protection_selected AND (protection_fee_cents >= 0)) OR ((NOT buyer_protection_selected) AND (protection_fee_cents = 0))));
alter table public."product_orders" add constraint "product_orders_protection_status_check" CHECK ((protection_status = ANY (ARRAY['not_selected'::text, 'awaiting_receipt'::text, 'active'::text, 'expired'::text, 'disputed'::text, 'resolved_buyer'::text, 'resolved_seller'::text])));
alter table public."product_orders" add constraint "product_orders_quantity_positive" CHECK ((quantity > 0));
alter table public."product_orders" add constraint "product_orders_status_check" CHECK ((status = ANY (ARRAY['pending'::text, 'accepted'::text, 'rejected'::text, 'cancelled'::text, 'delivered'::text, 'completed'::text, 'expired'::text])));
alter table public."product_pickup_points" add constraint "product_pickup_points_location_srid_check" CHECK ((st_srid(location) = 4326));
alter table public."product_variants" add constraint "product_variants_color_or_size" CHECK (((NULLIF(btrim(COALESCE(color, ''::text)), ''::text) IS NOT NULL) OR (NULLIF(btrim(COALESCE(size, ''::text)), ''::text) IS NOT NULL)));
alter table public."product_variants" add constraint "product_variants_quantity_check" CHECK ((quantity >= 0));
alter table public."products" add constraint "products_audience_check" CHECK ((audience = ANY (ARRAY['all'::text, 'men_only'::text, 'women_only'::text])));
alter table public."products" add constraint "products_condition_check" CHECK (((condition IS NULL) OR (condition = ANY (ARRAY['new'::text, 'like_new'::text, 'good_used'::text, 'used_with_defect'::text, 'used'::text]))));
alter table public."products" add constraint "products_currency_code" CHECK ((currency ~ '^[A-Z]{3}$'::text));
alter table public."products" add constraint "products_custom_category_name_length" CHECK (((custom_category_name IS NULL) OR ((length(btrim(custom_category_name)) >= 1) AND (length(btrim(custom_category_name)) <= 80))));
alter table public."products" add constraint "products_defect_details_required" CHECK (((condition IS DISTINCT FROM 'used_with_defect'::text) OR ((defects IS NOT NULL) AND (length(btrim(defects)) >= 3) AND (lower(btrim(defects)) <> ALL (ARRAY['لا يوجد'::text, 'لايوجد'::text, 'لا توجد'::text, 'مفيش'::text, 'مافيش'::text, 'بدون عيوب'::text, 'none'::text, 'no defects'::text, 'no defect'::text, 'aucun'::text, 'sans défaut'::text, 'sans defaut'::text])))));
alter table public."products" add constraint "products_location_length_check" CHECK (((location IS NULL) OR ((char_length(btrim(location)) <= 80) AND (location !~* '(street|road|building|apartment|flat|floor|unit|address|شارع|طريق|عمارة|عقار|شقة|الدور|منزل|عنوان)'::text))));
alter table public."products" add constraint "products_price_check" CHECK ((price >= (0)::numeric));
alter table public."products" add constraint "products_quantity_nonnegative" CHECK ((quantity >= 0));
alter table public."products" add constraint "products_status_check" CHECK ((status = ANY (ARRAY['draft'::text, 'published'::text, 'archived'::text])));
alter table public."products" add constraint "products_title_not_blank" CHECK ((length(TRIM(BOTH FROM title)) > 0));
alter table public."products" add constraint "products_view_count_check" CHECK ((view_count >= 0));
alter table public."profiles" add constraint "profiles_account_status_check" CHECK ((account_status = ANY (ARRAY['active'::text, 'frozen'::text, 'suspended'::text, 'deletion_requested'::text, 'deleted'::text])));
alter table public."profiles" add constraint "profiles_date_of_birth_sane" CHECK (((date_of_birth IS NULL) OR ((date_of_birth > '1900-01-01'::date) AND (date_of_birth <= CURRENT_DATE))));
alter table public."profiles" add constraint "profiles_gender_check" CHECK ((gender = ANY (ARRAY['male'::text, 'female'::text])));
alter table public."push_notification_deliveries" add constraint "push_notification_deliveries_attempts_check" CHECK ((attempts > 0));
alter table public."push_notification_deliveries" add constraint "push_notification_deliveries_status_check" CHECK ((status = ANY (ARRAY['processing'::text, 'sent'::text, 'failed'::text])));
alter table public."saved_searches" add constraint "saved_searches_query_check" CHECK (((char_length(TRIM(BOTH FROM query)) >= 1) AND (char_length(TRIM(BOTH FROM query)) <= 200)));
alter table public."search_synonyms" add constraint "search_synonyms_alias_length" CHECK (((char_length(btrim(alias_term)) >= 2) AND (char_length(btrim(alias_term)) <= 100)));
alter table public."search_synonyms" add constraint "search_synonyms_canonical_length" CHECK (((char_length(btrim(canonical_term)) >= 2) AND (char_length(btrim(canonical_term)) <= 100)));
alter table public."search_synonyms" add constraint "search_synonyms_language_code_check" CHECK ((language_code = ANY (ARRAY['ar'::text, 'en'::text, 'fr'::text])));
alter table public."search_synonyms" add constraint "search_synonyms_not_identical" CHECK ((normalized_canonical <> normalized_alias));
alter table public."seller_bundle_tiers" add constraint "seller_bundle_tiers_discount_percent_check" CHECK (((discount_percent > (0)::numeric) AND (discount_percent <= (50)::numeric)));
alter table public."seller_bundle_tiers" add constraint "seller_bundle_tiers_min_items_check" CHECK (((min_items >= 2) AND (min_items <= 99)));
alter table public."seller_follows" add constraint "seller_follows_check" CHECK ((follower_id <> seller_id));
alter table public."seller_invites" add constraint "seller_invites_check" CHECK (((redeemed_by IS NULL) = (redeemed_at IS NULL)));
alter table public."seller_invites" add constraint "seller_invites_max_products_check" CHECK (((max_products >= 1) AND (max_products <= 500)));
alter table public."seller_invites" add constraint "seller_invites_token_hash_check" CHECK ((token_hash ~ '^[0-9a-f]{64}$'::text));
alter table public."seller_pickup_addresses" add constraint "seller_pickup_addresses_address_check" CHECK (((char_length(btrim(address)) >= 5) AND (char_length(btrim(address)) <= 500)));
alter table public."seller_pickup_addresses" add constraint "seller_pickup_addresses_contact_phone_check" CHECK (((char_length(btrim(contact_phone)) >= 8) AND (char_length(btrim(contact_phone)) <= 30)));
alter table public."seller_pickup_addresses" add constraint "seller_pickup_addresses_landmark_check" CHECK (((landmark IS NULL) OR (char_length(btrim(landmark)) <= 200)));
alter table public."seller_pickup_addresses" add constraint "seller_pickup_addresses_latitude_check" CHECK (((latitude >= ('-90'::integer)::double precision) AND (latitude <= (90)::double precision)));
alter table public."seller_pickup_addresses" add constraint "seller_pickup_addresses_longitude_check" CHECK (((longitude >= ('-180'::integer)::double precision) AND (longitude <= (180)::double precision)));
alter table public."seller_pickup_addresses" add constraint "seller_pickup_addresses_pickup_instructions_check" CHECK (((pickup_instructions IS NULL) OR (char_length(btrim(pickup_instructions)) <= 500)));
alter table public."seller_public_locations" add constraint "seller_public_locations_area_check" CHECK (((area IS NULL) OR ((char_length(btrim(area)) >= 2) AND (char_length(btrim(area)) <= 100))));
alter table public."seller_public_locations" add constraint "seller_public_locations_city_check" CHECK (((char_length(btrim(city)) >= 2) AND (char_length(btrim(city)) <= 100)));
alter table public."seller_public_locations" add constraint "seller_public_locations_governorate_check" CHECK (((char_length(btrim(governorate)) >= 2) AND (char_length(btrim(governorate)) <= 80)));
alter table public."seller_reviews" add constraint "seller_reviews_comment_check" CHECK (((comment IS NULL) OR ((char_length(btrim(comment)) >= 1) AND (char_length(btrim(comment)) <= 1000))));
alter table public."seller_reviews" add constraint "seller_reviews_distinct_parties" CHECK ((buyer_id <> seller_id));
alter table public."seller_reviews" add constraint "seller_reviews_rating_check" CHECK (((rating >= 1) AND (rating <= 5)));
alter table public."seller_reviews" add constraint "seller_reviews_status_check" CHECK ((status = ANY (ARRAY['published'::text, 'hidden'::text])));
alter table public."seller_settlements" add constraint "seller_settlements_amount_cents_check" CHECK ((amount_cents >= 0));
alter table public."seller_settlements" add constraint "seller_settlements_currency_check" CHECK ((currency = 'EGP'::text));
alter table public."seller_settlements" add constraint "seller_settlements_status_check" CHECK ((status = ANY (ARRAY['on_hold'::text, 'eligible'::text, 'processing'::text, 'paid'::text, 'failed'::text, 'cancelled'::text])));
alter table public."seller_verifications" add constraint "seller_verifications_review_metadata_check" CHECK ((((status = 'pending'::text) AND (reviewed_at IS NULL) AND (reviewed_by IS NULL)) OR ((status <> 'pending'::text) AND (reviewed_at IS NOT NULL) AND (reviewed_by IS NOT NULL))));
alter table public."seller_verifications" add constraint "seller_verifications_status_check" CHECK ((status = ANY (ARRAY['pending'::text, 'verified'::text, 'rejected'::text, 'revoked'::text])));
alter table public."seller_verifications" add constraint "seller_verifications_verification_type_check" CHECK ((verification_type = ANY (ARRAY['identity'::text, 'store'::text])));
alter table public."service_areas" add constraint "service_areas_active_has_coverage_check" CHECK (((NOT is_active) OR (boundary IS NOT NULL) OR ((center IS NOT NULL) AND (max_road_distance_km IS NOT NULL))));
alter table public."service_areas" add constraint "service_areas_boundary_srid_check" CHECK (((boundary IS NULL) OR (st_srid(boundary) = 4326)));
alter table public."service_areas" add constraint "service_areas_boundary_valid_check" CHECK (((boundary IS NULL) OR st_isvalid(boundary)));
alter table public."service_areas" add constraint "service_areas_center_valid_check" CHECK (((center IS NULL) OR ((st_srid(center) = 4326) AND (geometrytype(center) = 'POINT'::text) AND st_isvalid(center))));
alter table public."service_areas" add constraint "service_areas_city_check" CHECK ((char_length(btrim(city)) > 0));
alter table public."service_areas" add constraint "service_areas_governorate_check" CHECK ((char_length(btrim(governorate)) > 0));
alter table public."service_areas" add constraint "service_areas_max_road_distance_km_check" CHECK (((max_road_distance_km IS NULL) OR ((max_road_distance_km > (0)::numeric) AND (max_road_distance_km <= (100)::numeric))));
alter table public."service_areas" add constraint "service_areas_name_ar_check" CHECK ((char_length(btrim(name_ar)) > 0));
alter table public."stores" add constraint "stores_activity_area_len" CHECK (((activity_area IS NULL) OR ((char_length(btrim(activity_area)) >= 2) AND (char_length(btrim(activity_area)) <= 80))));
alter table public."stores" add constraint "stores_description_check" CHECK (((description IS NULL) OR (char_length(btrim(description)) <= 1000)));
alter table public."stores" add constraint "stores_facebook_url_check" CHECK (((facebook_url IS NULL) OR (facebook_url ~ '^https://([a-z0-9-]+\.)?(facebook\.com|fb\.com)/.+'::text)));
alter table public."stores" add constraint "stores_instagram_url_check" CHECK (((instagram_url IS NULL) OR (instagram_url ~ '^https://([a-z0-9-]+\.)?instagram\.com/.+'::text)));
alter table public."stores" add constraint "stores_slug_format" CHECK (((slug ~ '^[a-z0-9][a-z0-9-]{1,28}[a-z0-9]$'::text) AND (slug <> ALL (ARRAY['admin'::text, 'app'::text, 'seller'::text, 'api'::text, 'kenza'::text, 'kenzahub'::text, 'support'::text, 'login'::text, 'register'::text, 'store'::text, 'stores'::text, 'product'::text, 'products'::text, 'auction'::text, 'auctions'::text, 'about'::text, 'terms'::text, 'privacy'::text, 'contact'::text, 'delete-account'::text, 'www'::text, 'mail'::text, 'info'::text, 'help'::text, 'blog'::text, 'discover'::text, 'home'::text, 'account'::text, 'messages'::text, 'notifications'::text, 'cart'::text, 'checkout'::text, 'orders'::text, 'favorites'::text, 'search'::text, 'category'::text, 'categories'::text, 'vintage'::text, 'wekala'::text]))));
alter table public."stores" add constraint "stores_status_check" CHECK ((status = ANY (ARRAY['active'::text, 'suspended'::text])));
alter table public."stores" add constraint "stores_store_name_check" CHECK (((char_length(btrim(store_name)) >= 2) AND (char_length(btrim(store_name)) <= 100)));
alter table public."stores" add constraint "stores_store_type_check" CHECK ((store_type = ANY (ARRAY['wekala_markets'::text, 'social_stores'::text, 'kenza_stock'::text, 'local_brands'::text, 'wekala_corner'::text, 'online_store'::text, 'individual_seller'::text, 'physical_shop'::text])));
alter table public."user_blocks" add constraint "user_blocks_check" CHECK ((blocker_id <> blocked_id));
alter table public."user_consents" add constraint "user_consents_consent_type_check" CHECK ((consent_type = ANY (ARRAY['privacy'::text, 'marketing'::text])));
alter table public."user_consents" add constraint "user_consents_withdrawal_order" CHECK (((withdrawn_at IS NULL) OR (withdrawn_at >= accepted_at)));
alter table public."user_reports" add constraint "user_reports_details_check" CHECK (((details IS NULL) OR (char_length(details) <= 2000)));
alter table public."user_reports" add constraint "user_reports_reason_check" CHECK ((reason = ANY (ARRAY['scam'::text, 'wrong_description'::text, 'prohibited_item'::text, 'harassment'::text, 'other'::text])));
alter table public."user_reports" add constraint "user_reports_status_check" CHECK ((status = ANY (ARRAY['open'::text, 'under_review'::text, 'resolved'::text, 'rejected'::text])));
alter table public."account_roles" add constraint "account_roles_granted_by_fkey" FOREIGN KEY (granted_by) REFERENCES auth.users(id) ON DELETE SET NULL;
alter table public."account_roles" add constraint "account_roles_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."admin_accounts" add constraint "admin_accounts_granted_by_fkey" FOREIGN KEY (granted_by) REFERENCES auth.users(id) ON DELETE SET NULL;
alter table public."admin_accounts" add constraint "admin_accounts_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE RESTRICT;
alter table public."ai_model_pricing" add constraint "ai_model_pricing_updated_by_fkey" FOREIGN KEY (updated_by) REFERENCES auth.users(id) ON DELETE SET NULL;
alter table public."ai_usage_events" add constraint "ai_usage_events_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."ai_usage_limits" add constraint "ai_usage_limits_updated_by_fkey" FOREIGN KEY (updated_by) REFERENCES auth.users(id) ON DELETE SET NULL;
alter table public."ai_usage_settings" add constraint "ai_usage_settings_updated_by_fkey" FOREIGN KEY (updated_by) REFERENCES auth.users(id) ON DELETE SET NULL;
alter table public."auction_audit_log" add constraint "auction_audit_log_actor_id_fkey" FOREIGN KEY (actor_id) REFERENCES auth.users(id) ON DELETE SET NULL;
alter table public."auction_audit_log" add constraint "auction_audit_log_auction_id_fkey" FOREIGN KEY (auction_id) REFERENCES product_auctions(id) ON DELETE SET NULL;
alter table public."auction_bids" add constraint "auction_bids_auction_id_fkey" FOREIGN KEY (auction_id) REFERENCES product_auctions(id) ON DELETE CASCADE;
alter table public."auction_bids" add constraint "auction_bids_bidder_id_fkey" FOREIGN KEY (bidder_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."auction_watches" add constraint "auction_watches_auction_id_fkey" FOREIGN KEY (auction_id) REFERENCES product_auctions(id) ON DELETE CASCADE;
alter table public."auction_watches" add constraint "auction_watches_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."bundle_order_items" add constraint "bundle_order_items_bundle_order_id_fkey" FOREIGN KEY (bundle_order_id) REFERENCES bundle_orders(id) ON DELETE CASCADE;
alter table public."bundle_order_items" add constraint "bundle_order_items_product_id_fkey" FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE RESTRICT;
alter table public."bundle_order_items" add constraint "bundle_order_items_variant_id_fkey" FOREIGN KEY (variant_id) REFERENCES product_variants(id) ON DELETE RESTRICT;
alter table public."bundle_orders" add constraint "bundle_orders_buyer_id_fkey" FOREIGN KEY (buyer_id) REFERENCES auth.users(id) ON DELETE RESTRICT;
alter table public."bundle_orders" add constraint "bundle_orders_delivery_service_area_id_fkey" FOREIGN KEY (delivery_service_area_id) REFERENCES service_areas(id);
alter table public."bundle_orders" add constraint "bundle_orders_seller_id_fkey" FOREIGN KEY (seller_id) REFERENCES auth.users(id) ON DELETE RESTRICT;
alter table public."buyer_protection_claims" add constraint "buyer_protection_claims_buyer_id_fkey" FOREIGN KEY (buyer_id) REFERENCES auth.users(id) ON DELETE RESTRICT;
alter table public."buyer_protection_claims" add constraint "buyer_protection_claims_order_id_fkey" FOREIGN KEY (order_id) REFERENCES product_orders(id) ON DELETE RESTRICT;
alter table public."buyer_protection_claims" add constraint "buyer_protection_claims_seller_id_fkey" FOREIGN KEY (seller_id) REFERENCES auth.users(id) ON DELETE RESTRICT;
alter table public."cart_items" add constraint "cart_items_product_id_fkey" FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE;
alter table public."cart_items" add constraint "cart_items_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."cart_items" add constraint "cart_items_variant_id_fkey" FOREIGN KEY (variant_id) REFERENCES product_variants(id) ON DELETE CASCADE;
alter table public."categories" add constraint "categories_parent_id_fkey" FOREIGN KEY (parent_id) REFERENCES categories(id) ON DELETE SET NULL;
alter table public."conversations" add constraint "conversations_buyer_id_fkey" FOREIGN KEY (buyer_id) REFERENCES auth.users(id) ON DELETE RESTRICT;
alter table public."conversations" add constraint "conversations_product_id_fkey" FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE RESTRICT;
alter table public."conversations" add constraint "conversations_seller_id_fkey" FOREIGN KEY (seller_id) REFERENCES auth.users(id) ON DELETE RESTRICT;
alter table public."device_tokens" add constraint "device_tokens_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."favorites" add constraint "favorites_product_id_fkey" FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE;
alter table public."favorites" add constraint "favorites_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."gender_change_requests" add constraint "gender_change_requests_member_id_fkey" FOREIGN KEY (member_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."gender_change_requests" add constraint "gender_change_requests_reviewed_by_fkey" FOREIGN KEY (reviewed_by) REFERENCES auth.users(id) ON DELETE SET NULL;
alter table public."hidden_finished_transactions" add constraint "hidden_finished_transactions_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."member_public_profiles" add constraint "member_public_profiles_id_fkey" FOREIGN KEY (id) REFERENCES profiles(id) ON DELETE CASCADE;
alter table public."messages" add constraint "messages_conversation_id_fkey" FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE RESTRICT;
alter table public."messages" add constraint "messages_sender_id_fkey" FOREIGN KEY (sender_id) REFERENCES auth.users(id) ON DELETE RESTRICT;
alter table public."notifications" add constraint "notifications_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."payments" add constraint "payments_order_id_fkey" FOREIGN KEY (order_id) REFERENCES product_orders(id);
alter table public."pro_seller_requests" add constraint "pro_seller_requests_reviewed_by_fkey" FOREIGN KEY (reviewed_by) REFERENCES auth.users(id) ON DELETE SET NULL;
alter table public."pro_seller_requests" add constraint "pro_seller_requests_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."product_auctions" add constraint "product_auctions_current_bidder_id_fkey" FOREIGN KEY (current_bidder_id) REFERENCES auth.users(id) ON DELETE SET NULL;
alter table public."product_auctions" add constraint "product_auctions_order_id_fkey" FOREIGN KEY (order_id) REFERENCES product_orders(id) ON DELETE SET NULL;
alter table public."product_auctions" add constraint "product_auctions_product_id_fkey" FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE;
alter table public."product_auctions" add constraint "product_auctions_reviewed_by_fkey" FOREIGN KEY (reviewed_by) REFERENCES auth.users(id) ON DELETE SET NULL;
alter table public."product_auctions" add constraint "product_auctions_seller_id_fkey" FOREIGN KEY (seller_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."product_auctions" add constraint "product_auctions_winner_id_fkey" FOREIGN KEY (winner_id) REFERENCES auth.users(id) ON DELETE SET NULL;
alter table public."product_images" add constraint "product_images_product_id_fkey" FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE;
alter table public."product_moderation" add constraint "product_moderation_owner_id_fkey" FOREIGN KEY (owner_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."product_moderation" add constraint "product_moderation_product_id_fkey" FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE SET NULL;
alter table public."product_offers" add constraint "product_offers_buyer_id_fkey" FOREIGN KEY (buyer_id) REFERENCES auth.users(id) ON DELETE RESTRICT;
alter table public."product_offers" add constraint "product_offers_delivery_service_area_id_fkey" FOREIGN KEY (delivery_service_area_id) REFERENCES service_areas(id);
alter table public."product_offers" add constraint "product_offers_product_id_fkey" FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE RESTRICT;
alter table public."product_offers" add constraint "product_offers_seller_id_fkey" FOREIGN KEY (seller_id) REFERENCES auth.users(id) ON DELETE RESTRICT;
alter table public."product_orders" add constraint "product_orders_buyer_id_fkey" FOREIGN KEY (buyer_id) REFERENCES auth.users(id) ON DELETE RESTRICT;
alter table public."product_orders" add constraint "product_orders_delivery_service_area_id_fkey" FOREIGN KEY (delivery_service_area_id) REFERENCES service_areas(id);
alter table public."product_orders" add constraint "product_orders_product_id_fkey" FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE RESTRICT;
alter table public."product_orders" add constraint "product_orders_seller_id_fkey" FOREIGN KEY (seller_id) REFERENCES auth.users(id) ON DELETE RESTRICT;
alter table public."product_orders" add constraint "product_orders_source_auction_id_fkey" FOREIGN KEY (source_auction_id) REFERENCES product_auctions(id) ON DELETE SET NULL;
alter table public."product_orders" add constraint "product_orders_source_offer_id_fkey" FOREIGN KEY (source_offer_id) REFERENCES product_offers(id) ON DELETE RESTRICT;
alter table public."product_orders" add constraint "product_orders_variant_product_fk" FOREIGN KEY (variant_id, product_id) REFERENCES product_variants(id, product_id) ON DELETE RESTRICT;
alter table public."product_pickup_points" add constraint "product_pickup_points_product_id_fkey" FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE;
alter table public."product_variants" add constraint "product_variants_product_id_fkey" FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE;
alter table public."products" add constraint "products_category_id_fkey" FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE SET NULL;
alter table public."products" add constraint "products_owner_id_fkey" FOREIGN KEY (owner_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."products" add constraint "products_service_area_id_fkey" FOREIGN KEY (service_area_id) REFERENCES service_areas(id) ON DELETE SET NULL;
alter table public."profiles" add constraint "profiles_id_fkey" FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."push_notification_deliveries" add constraint "push_notification_deliveries_device_token_id_fkey" FOREIGN KEY (device_token_id) REFERENCES device_tokens(id) ON DELETE CASCADE;
alter table public."push_notification_deliveries" add constraint "push_notification_deliveries_notification_id_fkey" FOREIGN KEY (notification_id) REFERENCES notifications(id) ON DELETE CASCADE;
alter table public."saved_searches" add constraint "saved_searches_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."search_synonyms" add constraint "search_synonyms_category_id_fkey" FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE CASCADE;
alter table public."seller_bundle_tiers" add constraint "seller_bundle_tiers_seller_id_fkey" FOREIGN KEY (seller_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."seller_follows" add constraint "seller_follows_follower_id_fkey" FOREIGN KEY (follower_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."seller_follows" add constraint "seller_follows_seller_id_fkey" FOREIGN KEY (seller_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."seller_invites" add constraint "seller_invites_created_by_fkey" FOREIGN KEY (created_by) REFERENCES auth.users(id) ON DELETE SET NULL;
alter table public."seller_invites" add constraint "seller_invites_redeemed_by_fkey" FOREIGN KEY (redeemed_by) REFERENCES auth.users(id) ON DELETE SET NULL;
alter table public."seller_phone_badge_status" add constraint "seller_phone_badge_status_seller_id_fkey" FOREIGN KEY (seller_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."seller_pickup_addresses" add constraint "seller_pickup_addresses_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."seller_public_locations" add constraint "seller_public_locations_seller_id_fkey" FOREIGN KEY (seller_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."seller_reviews" add constraint "seller_reviews_buyer_id_fkey" FOREIGN KEY (buyer_id) REFERENCES auth.users(id) ON DELETE RESTRICT;
alter table public."seller_reviews" add constraint "seller_reviews_order_id_fkey" FOREIGN KEY (order_id) REFERENCES product_orders(id) ON DELETE RESTRICT;
alter table public."seller_reviews" add constraint "seller_reviews_seller_id_fkey" FOREIGN KEY (seller_id) REFERENCES auth.users(id) ON DELETE RESTRICT;
alter table public."seller_settlements" add constraint "seller_settlements_order_id_fkey" FOREIGN KEY (order_id) REFERENCES product_orders(id) ON DELETE RESTRICT;
alter table public."seller_settlements" add constraint "seller_settlements_seller_id_fkey" FOREIGN KEY (seller_id) REFERENCES auth.users(id) ON DELETE RESTRICT;
alter table public."seller_verifications" add constraint "seller_verifications_reviewed_by_fkey" FOREIGN KEY (reviewed_by) REFERENCES auth.users(id) ON DELETE SET NULL;
alter table public."seller_verifications" add constraint "seller_verifications_seller_id_fkey" FOREIGN KEY (seller_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."stores" add constraint "stores_owner_id_fkey" FOREIGN KEY (owner_id) REFERENCES auth.users(id) ON DELETE RESTRICT;
alter table public."user_blocks" add constraint "user_blocks_blocked_id_fkey" FOREIGN KEY (blocked_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."user_blocks" add constraint "user_blocks_blocker_id_fkey" FOREIGN KEY (blocker_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."user_consents" add constraint "user_consents_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public."user_reports" add constraint "user_reports_product_id_fkey" FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE SET NULL;
alter table public."user_reports" add constraint "user_reports_reported_user_id_fkey" FOREIGN KEY (reported_user_id) REFERENCES profiles(id) ON DELETE SET NULL;
alter table public."user_reports" add constraint "user_reports_reporter_id_fkey" FOREIGN KEY (reporter_id) REFERENCES profiles(id) ON DELETE CASCADE;

-- ============================================================
-- Indexes (غير المرتبطة بقيود؛ المرتبطة بقيود اتعملت مع القيود)
-- ============================================================

CREATE INDEX account_roles_user_active_idx ON public.account_roles USING btree (user_id, is_active);
CREATE INDEX admin_user_data_access_subject_time_idx ON public.admin_user_data_access_log USING btree (subject_user_id, accessed_at DESC);
CREATE INDEX ai_model_pricing_updated_by_idx ON public.ai_model_pricing USING btree (updated_by);
CREATE INDEX ai_usage_events_consumed_at_idx ON public.ai_usage_events USING btree (consumed_at DESC);
CREATE INDEX ai_usage_events_user_service_day_idx ON public.ai_usage_events USING btree (user_id, service_key, consumed_at DESC);
CREATE INDEX ai_usage_limits_updated_by_idx ON public.ai_usage_limits USING btree (updated_by);
CREATE INDEX ai_usage_settings_updated_by_idx ON public.ai_usage_settings USING btree (updated_by);
CREATE INDEX auction_audit_log_auction_idx ON public.auction_audit_log USING btree (auction_id, created_at DESC);
CREATE INDEX auction_audit_log_created_idx ON public.auction_audit_log USING btree (created_at DESC);
CREATE INDEX auction_bids_auction_created_idx ON public.auction_bids USING btree (auction_id, created_at DESC);
CREATE INDEX auction_bids_bidder_idx ON public.auction_bids USING btree (bidder_id, created_at DESC);
CREATE INDEX auction_watches_auction_idx ON public.auction_watches USING btree (auction_id);
CREATE INDEX auction_watches_user_idx ON public.auction_watches USING btree (user_id, created_at DESC);
CREATE INDEX bundle_order_items_order_idx ON public.bundle_order_items USING btree (bundle_order_id, created_at);
CREATE INDEX bundle_order_items_product_idx ON public.bundle_order_items USING btree (product_id);
CREATE UNIQUE INDEX bundle_order_items_unique_line_idx ON public.bundle_order_items USING btree (bundle_order_id, product_id, COALESCE(variant_id, '00000000-0000-0000-0000-000000000000'::uuid));
CREATE INDEX bundle_orders_accepted_hold_expiry_idx ON public.bundle_orders USING btree (hold_expires_at) WHERE (status = 'accepted'::text);
CREATE INDEX bundle_orders_buyer_created_idx ON public.bundle_orders USING btree (buyer_id, created_at DESC);
CREATE INDEX bundle_orders_seller_created_idx ON public.bundle_orders USING btree (seller_id, created_at DESC);
CREATE INDEX buyer_protection_claims_seller_idx ON public.buyer_protection_claims USING btree (seller_id, created_at DESC);
CREATE UNIQUE INDEX cart_items_user_product_variant_uidx ON public.cart_items USING btree (user_id, product_id, COALESCE(variant_id, '00000000-0000-0000-0000-000000000000'::uuid));
CREATE INDEX categories_parent_id_idx ON public.categories USING btree (parent_id);
CREATE INDEX categories_parent_sort_order_idx ON public.categories USING btree (parent_id, sort_order) WHERE is_active;
CREATE INDEX categories_search_name_ar_trgm_idx ON public.categories USING gin (search_name_ar_normalized gin_trgm_ops) WHERE is_active;
CREATE INDEX categories_search_name_en_trgm_idx ON public.categories USING gin (search_name_en_normalized gin_trgm_ops) WHERE is_active;
CREATE INDEX categories_search_name_fr_trgm_idx ON public.categories USING gin (search_name_fr_normalized gin_trgm_ops) WHERE is_active;
CREATE INDEX conversations_buyer_last_message_idx ON public.conversations USING btree (buyer_id, last_message_at DESC);
CREATE INDEX conversations_seller_last_message_idx ON public.conversations USING btree (seller_id, last_message_at DESC);
CREATE INDEX device_tokens_user_active_idx ON public.device_tokens USING btree (user_id) WHERE (is_active = true);
CREATE INDEX favorites_product_id_idx ON public.favorites USING btree (product_id);
CREATE INDEX favorites_user_created_at_idx ON public.favorites USING btree (user_id, created_at DESC);
CREATE INDEX gender_change_requests_member_created_idx ON public.gender_change_requests USING btree (member_id, created_at DESC);
CREATE UNIQUE INDEX gender_change_requests_one_pending_per_member ON public.gender_change_requests USING btree (member_id) WHERE (status = 'pending'::text);
CREATE INDEX gender_change_requests_reviewed_by_idx ON public.gender_change_requests USING btree (reviewed_by);
CREATE INDEX messages_conversation_created_idx ON public.messages USING btree (conversation_id, created_at);
CREATE INDEX messages_sender_id_idx ON public.messages USING btree (sender_id);
CREATE INDEX notifications_user_created_idx ON public.notifications USING btree (user_id, created_at DESC);
CREATE INDEX notifications_user_unread_idx ON public.notifications USING btree (user_id, created_at DESC) WHERE (is_read = false);
CREATE UNIQUE INDEX one_pending_account_deletion_per_user ON public.account_deletion_requests USING btree (user_id) WHERE (status = ANY (ARRAY['pending'::text, 'processing'::text]));
CREATE INDEX payment_webhook_events_provider_delivery_lookup ON public.payment_webhook_events USING btree (provider, provider_transaction_id, event_kind, payload_hash);
CREATE INDEX payment_webhook_events_provider_received_idx ON public.payment_webhook_events USING btree (provider, received_at DESC);
CREATE UNIQUE INDEX payments_one_active_attempt_per_order ON public.payments USING btree (order_id) WHERE (status = ANY (ARRAY['pending'::text, 'authorized'::text]));
CREATE INDEX payments_order_history_idx ON public.payments USING btree (order_id, created_at DESC);
CREATE INDEX payments_paymob_order_idx ON public.payments USING btree (paymob_order_id);
CREATE INDEX payments_provider_order_lookup ON public.payments USING btree (provider, provider_order_id) WHERE (provider_order_id IS NOT NULL);
CREATE UNIQUE INDEX payments_provider_transaction_unique ON public.payments USING btree (provider, provider_transaction_id) WHERE (provider_transaction_id IS NOT NULL);
CREATE INDEX paymob_webhook_events_delivery_lookup ON public.paymob_webhook_events USING btree (paymob_transaction_id, event_kind, payload_hash);
CREATE INDEX paymob_webhook_events_transaction_idx ON public.paymob_webhook_events USING btree (paymob_transaction_id, received_at DESC);
CREATE UNIQUE INDEX paymob_webhook_events_unique_event_id ON public.paymob_webhook_events USING btree (event_id) WHERE (event_id IS NOT NULL);
CREATE UNIQUE INDEX pro_seller_one_pending_request_per_user ON public.pro_seller_requests USING btree (user_id) WHERE (status = 'pending'::text);
CREATE INDEX pro_seller_requests_status_created_idx ON public.pro_seller_requests USING btree (status, created_at DESC);
CREATE UNIQUE INDEX product_auctions_one_active_per_product ON public.product_auctions USING btree (product_id) WHERE (status = ANY (ARRAY['pending_review'::text, 'active'::text]));
CREATE INDEX product_auctions_product_created_idx ON public.product_auctions USING btree (product_id, created_at DESC);
CREATE INDEX product_auctions_seller_idx ON public.product_auctions USING btree (seller_id, created_at DESC);
CREATE INDEX product_auctions_status_ends_idx ON public.product_auctions USING btree (status, ends_at);
CREATE INDEX product_auctions_winner_idx ON public.product_auctions USING btree (winner_id, finalized_at DESC) WHERE (winner_id IS NOT NULL);
CREATE INDEX product_images_product_sort_idx ON public.product_images USING btree (product_id, sort_order);
CREATE INDEX product_moderation_owner_created_idx ON public.product_moderation USING btree (owner_id, created_at DESC);
CREATE INDEX product_moderation_retry_idx ON public.product_moderation USING btree (status, next_retry_at) WHERE (next_retry_at IS NOT NULL);
CREATE INDEX product_offers_buyer_created_idx ON public.product_offers USING btree (buyer_id, created_at DESC);
CREATE INDEX product_offers_product_id_idx ON public.product_offers USING btree (product_id);
CREATE INDEX product_offers_seller_created_idx ON public.product_offers USING btree (seller_id, created_at DESC);
CREATE INDEX product_orders_accepted_hold_expiry_idx ON public.product_orders USING btree (hold_expires_at) WHERE (status = 'accepted'::text);
CREATE INDEX product_orders_buyer_created_idx ON public.product_orders USING btree (buyer_id, created_at DESC);
CREATE UNIQUE INDEX product_orders_one_pending_per_buyer_product ON public.product_orders USING btree (product_id, buyer_id) WHERE (status = 'pending'::text);
CREATE UNIQUE INDEX product_orders_one_per_auction ON public.product_orders USING btree (source_auction_id) WHERE (source_auction_id IS NOT NULL);
CREATE INDEX product_orders_product_id_idx ON public.product_orders USING btree (product_id);
CREATE INDEX product_orders_seller_created_idx ON public.product_orders USING btree (seller_id, created_at DESC);
CREATE UNIQUE INDEX product_orders_source_offer_id_unique ON public.product_orders USING btree (source_offer_id) WHERE (source_offer_id IS NOT NULL);
CREATE INDEX product_orders_variant_product_idx ON public.product_orders USING btree (variant_id, product_id);
CREATE INDEX product_pickup_points_location_gix ON public.product_pickup_points USING gist (location);
CREATE UNIQUE INDEX product_variants_unique_combination ON public.product_variants USING btree (product_id, lower(btrim(COALESCE(color, ''::text))), lower(btrim(COALESCE(size, ''::text))));
CREATE INDEX products_category_id_idx ON public.products USING btree (category_id);
CREATE INDEX products_owner_id_idx ON public.products USING btree (owner_id);
CREATE INDEX products_public_category_price_idx ON public.products USING btree (category_id, price) WHERE (status = 'published'::text);
CREATE INDEX products_public_listing_idx ON public.products USING btree (created_at DESC) WHERE (status = 'published'::text);
CREATE INDEX products_public_price_idx ON public.products USING btree (price) WHERE (status = 'published'::text);
CREATE INDEX products_published_service_area_idx ON public.products USING btree (service_area_id) WHERE ((status = 'published'::text) AND (service_area_id IS NOT NULL));
CREATE INDEX products_search_custom_category_trgm_idx ON public.products USING gin (search_custom_category_normalized gin_trgm_ops) WHERE (status = 'published'::text);
CREATE INDEX products_search_description_trgm_idx ON public.products USING gin (search_description_normalized gin_trgm_ops) WHERE (status = 'published'::text);
CREATE INDEX products_search_title_trgm_idx ON public.products USING gin (search_title_normalized gin_trgm_ops) WHERE (status = 'published'::text);
CREATE INDEX saved_searches_user_created_idx ON public.saved_searches USING btree (user_id, created_at DESC);
CREATE UNIQUE INDEX saved_searches_user_query_unique ON public.saved_searches USING btree (user_id, query);
CREATE INDEX search_synonyms_alias_trgm_idx ON public.search_synonyms USING gin (normalized_alias gin_trgm_ops) WHERE is_active;
CREATE UNIQUE INDEX search_synonyms_alias_unique_idx ON public.search_synonyms USING btree (language_code, normalized_alias, COALESCE(category_id, '00000000-0000-0000-0000-000000000000'::uuid));
CREATE INDEX search_synonyms_category_id_idx ON public.search_synonyms USING btree (category_id);
CREATE INDEX seller_bundle_tiers_seller_active_idx ON public.seller_bundle_tiers USING btree (seller_id, min_items) WHERE is_active;
CREATE INDEX seller_follows_seller_idx ON public.seller_follows USING btree (seller_id, created_at DESC);
CREATE INDEX seller_reviews_seller_created_idx ON public.seller_reviews USING btree (seller_id, created_at DESC) WHERE (status = 'published'::text);
CREATE INDEX seller_settlements_seller_status_idx ON public.seller_settlements USING btree (seller_id, status, eligible_at);
CREATE UNIQUE INDEX seller_verifications_one_pending_idx ON public.seller_verifications USING btree (seller_id, verification_type) WHERE (status = 'pending'::text);
CREATE INDEX seller_verifications_verified_idx ON public.seller_verifications USING btree (seller_id, verification_type) WHERE (status = 'verified'::text);
CREATE INDEX service_areas_boundary_gix ON public.service_areas USING gist (boundary);
CREATE UNIQUE INDEX service_areas_governorate_city_name_ar_uidx ON public.service_areas USING btree (lower(governorate), lower(city), lower(name_ar));
CREATE UNIQUE INDEX stores_slug_key ON public.stores USING btree (slug);
CREATE INDEX user_consents_user_type_idx ON public.user_consents USING btree (user_id, consent_type, accepted_at DESC);
CREATE INDEX user_reports_status_created_idx ON public.user_reports USING btree (status, created_at DESC);

-- ============================================================
-- Views
-- ============================================================

create or replace view public."ai_usage_daily_summary" as
 SELECT date_trunc('day'::text, (consumed_at AT TIME ZONE 'utc'::text)) AS usage_day_utc,
    service_key,
    model,
    tier,
    count(*) AS gemini_attempts,
    count(DISTINCT user_id) AS active_users,
    (COALESCE(sum(input_tokens), (0)::numeric))::bigint AS input_tokens,
    (COALESCE(sum(output_tokens), (0)::numeric))::bigint AS output_tokens,
    sum(estimated_cost_usd) AS estimated_cost_usd
   FROM ai_usage_events
  GROUP BY (date_trunc('day'::text, (consumed_at AT TIME ZONE 'utc'::text))), service_key, model, tier;
alter view public."ai_usage_daily_summary" set (security_invoker=true);
create or replace view public."ai_usage_monthly_overview" as
 WITH month_usage AS (
         SELECT count(*) AS gemini_attempts,
            count(DISTINCT ai_usage_events.user_id) AS active_users,
            (COALESCE(sum(ai_usage_events.input_tokens), (0)::numeric))::bigint AS input_tokens,
            (COALESCE(sum(ai_usage_events.output_tokens), (0)::numeric))::bigint AS output_tokens,
            sum(ai_usage_events.estimated_cost_usd) AS estimated_cost_usd
           FROM ai_usage_events
          WHERE (ai_usage_events.consumed_at >= (date_trunc('month'::text, (now() AT TIME ZONE 'utc'::text)) AT TIME ZONE 'utc'::text))
        ), settings AS (
         SELECT ai_usage_settings.monthly_budget_usd
           FROM ai_usage_settings
          WHERE (ai_usage_settings.id = 1)
        )
 SELECT date_trunc('month'::text, (now() AT TIME ZONE 'utc'::text)) AS month_utc,
    month_usage.gemini_attempts,
    month_usage.active_users,
    month_usage.input_tokens,
    month_usage.output_tokens,
    month_usage.estimated_cost_usd,
    settings.monthly_budget_usd,
        CASE
            WHEN (settings.monthly_budget_usd IS NULL) THEN 'budget_not_set'::text
            WHEN (month_usage.estimated_cost_usd IS NULL) THEN 'cost_not_available'::text
            WHEN (month_usage.estimated_cost_usd >= (settings.monthly_budget_usd * 0.90)) THEN 'alert_90_percent'::text
            WHEN (month_usage.estimated_cost_usd >= (settings.monthly_budget_usd * 0.70)) THEN 'alert_70_percent'::text
            ELSE 'within_budget'::text
        END AS budget_alert_level
   FROM (month_usage
     CROSS JOIN settings);
alter view public."ai_usage_monthly_overview" set (security_invoker=true);
create or replace view public."order_payment_summary" as
 SELECT o.id AS order_id,
    o.payment_status,
    o.paid_at,
    o.delivery_sla_deadline,
    o.admin_review_required,
    p.product_price_cents,
    p.fee_cents,
    p.delivery_fee_cents,
    p.amount_cents,
    p.currency,
    p.status AS attempt_status,
    p.created_at AS attempt_created_at
   FROM (product_orders o
     LEFT JOIN LATERAL ( SELECT pp.product_price_cents,
            pp.fee_cents,
            pp.delivery_fee_cents,
            pp.amount_cents,
            pp.currency,
            pp.status,
            pp.created_at
           FROM payments pp
          WHERE (pp.order_id = o.id)
          ORDER BY pp.created_at DESC
         LIMIT 1) p ON (true))
  WHERE ((o.buyer_id = ( SELECT auth.uid() AS uid)) OR (o.seller_id = ( SELECT auth.uid() AS uid)));
alter view public."order_payment_summary" set (security_invoker=false, security_barrier=true);
create or replace view public."payment_attempts_needing_review" as
 SELECT id AS payment_id,
    order_id,
    status,
    creation_state,
    paymob_order_id,
    paymob_transaction_id,
    amount_cents,
    currency,
    created_at,
    updated_at,
    last_error
   FROM payments p
  WHERE ((creation_state = 'unknown'::text) OR (status = ANY (ARRAY['authorized'::text, 'refund_required'::text, 'void_required'::text])));
alter view public."payment_attempts_needing_review" set (security_invoker=false, security_barrier=true);
create or replace view public."seller_public_badges" as
 SELECT seller_verifications.seller_id,
    seller_verifications.verification_type AS badge_type,
    seller_verifications.reviewed_at AS verified_at
   FROM seller_verifications
  WHERE (seller_verifications.status = 'verified'::text)
UNION ALL
 SELECT seller_phone_badge_status.seller_id,
    'phone'::text AS badge_type,
    seller_phone_badge_status.verified_at
   FROM seller_phone_badge_status;
alter view public."seller_public_badges" set (security_invoker=true, security_barrier=true);
create or replace view public."seller_public_reviews" as
 SELECT id,
    seller_id,
    rating,
    comment,
    created_at
   FROM seller_reviews
  WHERE (status = 'published'::text);
alter view public."seller_public_reviews" set (security_invoker=true, security_barrier=true);
create or replace view public."seller_review_summaries" as
 SELECT seller_id,
    round(avg(rating), 2) AS average_rating,
    count(*) AS review_count
   FROM seller_reviews
  WHERE (status = 'published'::text)
  GROUP BY seller_id;
alter view public."seller_review_summaries" set (security_invoker=true, security_barrier=true);

-- ============================================================
-- Triggers على جداول public
-- ============================================================

CREATE TRIGGER set_ai_model_pricing_audit BEFORE UPDATE ON public.ai_model_pricing FOR EACH ROW EXECUTE FUNCTION set_ai_usage_admin_audit();
CREATE TRIGGER set_ai_usage_limits_audit BEFORE UPDATE ON public.ai_usage_limits FOR EACH ROW EXECUTE FUNCTION set_ai_usage_admin_audit();
CREATE TRIGGER set_ai_usage_settings_audit BEFORE UPDATE ON public.ai_usage_settings FOR EACH ROW EXECUTE FUNCTION set_ai_usage_admin_audit();
CREATE TRIGGER trg_auction_settings_audit AFTER UPDATE ON public.auction_settings FOR EACH ROW EXECUTE FUNCTION auction_settings_audit_trigger();
CREATE TRIGGER trg_guard_auction_listing_bundle_item_insert BEFORE INSERT ON public.bundle_order_items FOR EACH ROW EXECUTE FUNCTION guard_auction_listing_bundle_item_insert();
CREATE TRIGGER trg_prevent_bundle_item_changes BEFORE DELETE OR UPDATE ON public.bundle_order_items FOR EACH ROW EXECUTE FUNCTION prevent_bundle_item_changes();
CREATE TRIGGER a_require_verified_bundle_delivery_snapshot BEFORE INSERT ON public.bundle_orders FOR EACH ROW EXECUTE FUNCTION require_verified_bundle_delivery_snapshot();
CREATE TRIGGER trg_set_bundle_order_expiry BEFORE INSERT OR UPDATE ON public.bundle_orders FOR EACH ROW EXECUTE FUNCTION set_bundle_order_expiry();
CREATE TRIGGER trg_validate_bundle_order_status_transition BEFORE UPDATE ON public.bundle_orders FOR EACH ROW EXECUTE FUNCTION validate_bundle_order_status_transition();
CREATE TRIGGER trg_hold_settlement_for_protection_claim AFTER INSERT ON public.buyer_protection_claims FOR EACH ROW EXECUTE FUNCTION hold_settlement_for_protection_claim();
CREATE TRIGGER apply_gender_change_request_trigger BEFORE UPDATE OF status ON public.gender_change_requests FOR EACH ROW EXECUTE FUNCTION apply_gender_change_request();
CREATE TRIGGER messages_block_guard BEFORE INSERT ON public.messages FOR EACH ROW EXECUTE FUNCTION enforce_message_block();
CREATE TRIGGER trg_notify_new_message AFTER INSERT ON public.messages FOR EACH ROW EXECUTE FUNCTION notify_new_message();
CREATE TRIGGER push_notifications_insert AFTER INSERT ON public.notifications FOR EACH ROW EXECUTE FUNCTION dispatch_kenza_push_notification();
CREATE TRIGGER trg_payment_webhook_events_immutable BEFORE DELETE OR UPDATE ON public.payment_webhook_events FOR EACH ROW EXECUTE FUNCTION prevent_payment_webhook_event_raw_change();
CREATE TRIGGER trg_set_payments_updated_at BEFORE UPDATE ON public.payments FOR EACH ROW EXECUTE FUNCTION set_payments_updated_at();
CREATE TRIGGER trg_paymob_webhook_events_immutable BEFORE DELETE OR UPDATE ON public.paymob_webhook_events FOR EACH ROW EXECUTE FUNCTION prevent_paymob_webhook_event_raw_change();
CREATE TRIGGER guard_auction_single_item BEFORE INSERT ON public.product_auctions FOR EACH ROW EXECUTE FUNCTION guard_auction_single_item();
CREATE TRIGGER trg_auction_audit AFTER INSERT OR UPDATE OF status ON public.product_auctions FOR EACH ROW EXECUTE FUNCTION auction_audit_trigger();
CREATE TRIGGER product_images_reset_moderation AFTER INSERT OR DELETE OR UPDATE ON public.product_images FOR EACH ROW EXECUTE FUNCTION reset_product_moderation_after_image_change();
CREATE TRIGGER trg_guard_auction_listing_image_change BEFORE INSERT OR DELETE OR UPDATE ON public.product_images FOR EACH ROW EXECUTE FUNCTION guard_auction_listing_image_change();
CREATE TRIGGER product_offers_daily_limit BEFORE INSERT ON public.product_offers FOR EACH ROW EXECUTE FUNCTION enforce_daily_offer_limit();
CREATE TRIGGER trg_guard_auction_listing_offer_insert BEFORE INSERT ON public.product_offers FOR EACH ROW EXECUTE FUNCTION guard_auction_listing_offer_insert();
CREATE TRIGGER trg_notify_offer_activity AFTER INSERT OR UPDATE OF status ON public.product_offers FOR EACH ROW EXECUTE FUNCTION notify_offer_activity();
CREATE TRIGGER trg_validate_product_offer_insert BEFORE INSERT ON public.product_offers FOR EACH ROW EXECUTE FUNCTION validate_product_offer_insert();
CREATE TRIGGER trg_validate_product_offer_status_transition BEFORE UPDATE OF status ON public.product_offers FOR EACH ROW EXECUTE FUNCTION validate_product_offer_status_transition();
CREATE TRIGGER a_require_verified_delivery_snapshot BEFORE INSERT ON public.product_orders FOR EACH ROW EXECUTE FUNCTION require_verified_delivery_snapshot();
CREATE TRIGGER trg_10_apply_checkout_order_lifecycle BEFORE UPDATE ON public.product_orders FOR EACH ROW EXECUTE FUNCTION apply_checkout_order_lifecycle();
CREATE TRIGGER trg_20_enforce_checkout_fulfillment_payment BEFORE UPDATE OF status ON public.product_orders FOR EACH ROW EXECUTE FUNCTION enforce_checkout_fulfillment_payment();
CREATE TRIGGER trg_create_seller_settlement_on_receipt AFTER UPDATE ON public.product_orders FOR EACH ROW EXECUTE FUNCTION create_seller_settlement_on_receipt();
CREATE TRIGGER trg_notify_order_activity AFTER INSERT OR UPDATE OF status ON public.product_orders FOR EACH ROW EXECUTE FUNCTION notify_order_activity();
CREATE TRIGGER trg_set_product_order_expiry BEFORE INSERT ON public.product_orders FOR EACH ROW EXECUTE FUNCTION set_product_order_expiry();
CREATE TRIGGER trg_validate_product_order_insert BEFORE INSERT ON public.product_orders FOR EACH ROW EXECUTE FUNCTION validate_product_order_insert();
CREATE TRIGGER trg_validate_product_order_status_transition BEFORE UPDATE OF status ON public.product_orders FOR EACH ROW EXECUTE FUNCTION validate_product_order_status_transition();
CREATE TRIGGER trg_zz_pickup_snapshot_guard BEFORE UPDATE ON public.product_orders FOR EACH ROW EXECUTE FUNCTION guard_pickup_address_snapshot();
CREATE TRIGGER trg_product_pickup_points_updated_at BEFORE UPDATE ON public.product_pickup_points FOR EACH ROW EXECUTE FUNCTION set_location_updated_at();
CREATE TRIGGER trg_guard_auction_listing_variant_change BEFORE INSERT OR DELETE OR UPDATE ON public.product_variants FOR EACH ROW EXECUTE FUNCTION guard_auction_listing_variant_change();
CREATE TRIGGER trg_guard_bundle_reserved_variant_quantity BEFORE UPDATE OF quantity ON public.product_variants FOR EACH ROW EXECUTE FUNCTION guard_bundle_reserved_variant_quantity();
CREATE TRIGGER products_require_image_moderation BEFORE INSERT OR UPDATE ON public.products FOR EACH ROW EXECUTE FUNCTION guard_product_publication_with_moderation();
CREATE TRIGGER trg_guard_auction_listing_product_delete BEFORE DELETE ON public.products FOR EACH ROW EXECUTE FUNCTION guard_auction_listing_product_delete();
CREATE TRIGGER trg_guard_auction_listing_product_update BEFORE UPDATE ON public.products FOR EACH ROW EXECUTE FUNCTION guard_auction_listing_product_update();
CREATE TRIGGER trg_guard_product_variant_mode BEFORE INSERT OR UPDATE OF has_variants, owner_id ON public.products FOR EACH ROW EXECUTE FUNCTION guard_product_variant_mode();
CREATE TRIGGER trg_guard_reserved_product_metadata BEFORE UPDATE OF condition, location, quantity ON public.products FOR EACH ROW EXECUTE FUNCTION guard_reserved_product_metadata();
CREATE TRIGGER trg_notify_followers_new_product AFTER UPDATE OF status ON public.products FOR EACH ROW EXECUTE FUNCTION notify_followers_new_product();
CREATE TRIGGER trg_notify_product_review_outcome AFTER UPDATE OF status, review_rejection_reason ON public.products FOR EACH ROW EXECUTE FUNCTION notify_product_review_outcome();
CREATE TRIGGER trg_validate_product_service_area BEFORE INSERT OR UPDATE OF service_area_id ON public.products FOR EACH ROW EXECUTE FUNCTION validate_product_service_area();
CREATE TRIGGER guard_profile_gender_change_trigger BEFORE UPDATE OF gender ON public.profiles FOR EACH ROW EXECUTE FUNCTION guard_profile_gender_change();
CREATE TRIGGER sync_member_public_profile_after_profile_change AFTER INSERT OR UPDATE OF display_name, avatar_url ON public.profiles FOR EACH ROW EXECUTE FUNCTION sync_member_public_profile();
CREATE TRIGGER trg_enforce_seller_bundle_tier_limit BEFORE INSERT OR UPDATE OF is_active ON public.seller_bundle_tiers FOR EACH ROW EXECUTE FUNCTION enforce_seller_bundle_tier_limit();
CREATE TRIGGER trg_set_seller_public_location_updated_at BEFORE UPDATE ON public.seller_public_locations FOR EACH ROW EXECUTE FUNCTION set_seller_public_location_updated_at();
CREATE TRIGGER trg_service_areas_updated_at BEFORE UPDATE ON public.service_areas FOR EACH ROW EXECUTE FUNCTION set_location_updated_at();
CREATE TRIGGER stores_assign_slug BEFORE INSERT ON public.stores FOR EACH ROW EXECUTE FUNCTION kenza_assign_store_slug();

-- ============================================================
-- Row Level Security: تفعيل
-- ============================================================

alter table public."account_deletion_requests" enable row level security;
alter table public."account_roles" enable row level security;
alter table public."admin_accounts" enable row level security;
alter table public."admin_actions" enable row level security;
alter table public."admin_user_data_access_log" enable row level security;
alter table public."ai_model_pricing" enable row level security;
alter table public."ai_usage_events" enable row level security;
alter table public."ai_usage_limits" enable row level security;
alter table public."ai_usage_settings" enable row level security;
alter table public."auction_audit_log" enable row level security;
alter table public."auction_bids" enable row level security;
alter table public."auction_settings" enable row level security;
alter table public."auction_watches" enable row level security;
alter table public."bundle_order_items" enable row level security;
alter table public."bundle_orders" enable row level security;
alter table public."buyer_protection_claims" enable row level security;
alter table public."cart_items" enable row level security;
alter table public."categories" enable row level security;
alter table public."conversations" enable row level security;
alter table public."device_tokens" enable row level security;
alter table public."favorites" enable row level security;
alter table public."gender_change_requests" enable row level security;
alter table public."hidden_finished_transactions" enable row level security;
alter table public."member_public_profiles" enable row level security;
alter table public."messages" enable row level security;
alter table public."notifications" enable row level security;
alter table public."payment_webhook_events" enable row level security;
alter table public."payments" enable row level security;
alter table public."paymob_webhook_events" enable row level security;
alter table public."pro_seller_requests" enable row level security;
alter table public."product_auctions" enable row level security;
alter table public."product_images" enable row level security;
alter table public."product_moderation" enable row level security;
alter table public."product_offers" enable row level security;
alter table public."product_orders" enable row level security;
alter table public."product_pickup_points" enable row level security;
alter table public."product_variants" enable row level security;
alter table public."products" enable row level security;
alter table public."profiles" enable row level security;
alter table public."push_notification_deliveries" enable row level security;
alter table public."saved_searches" enable row level security;
alter table public."search_synonyms" enable row level security;
alter table public."seller_bundle_tiers" enable row level security;
alter table public."seller_follows" enable row level security;
alter table public."seller_invites" enable row level security;
alter table public."seller_phone_badge_status" enable row level security;
alter table public."seller_pickup_addresses" enable row level security;
alter table public."seller_public_locations" enable row level security;
alter table public."seller_reviews" enable row level security;
alter table public."seller_settlements" enable row level security;
alter table public."seller_verifications" enable row level security;
alter table public."service_areas" enable row level security;
alter table public."stores" enable row level security;
alter table public."user_blocks" enable row level security;
alter table public."user_consents" enable row level security;
alter table public."user_reports" enable row level security;

-- ============================================================
-- RLS Policies
-- ============================================================

create policy "Members read own deletion requests" on public."account_deletion_requests" as permissive for select to authenticated using ((user_id = ( SELECT auth.uid() AS uid)));
create policy "Users can read their own account roles or admins can read all" on public."account_roles" as permissive for select to authenticated using (((user_id = ( SELECT auth.uid() AS uid)) OR is_kenza_admin()));
create policy "Admins can read admin registry" on public."admin_accounts" as permissive for select to authenticated using (is_kenza_admin());
create policy "Admins read admin actions" on public."admin_actions" as permissive for select to authenticated using (is_kenza_admin());
create policy "Admins read access audit" on public."admin_user_data_access_log" as permissive for select to authenticated using (is_kenza_admin());
create policy "Kenza admins read AI model pricing" on public."ai_model_pricing" as permissive for select to authenticated using (( SELECT is_kenza_admin() AS is_kenza_admin));
create policy "Kenza admins update AI model pricing" on public."ai_model_pricing" as permissive for update to authenticated using (( SELECT is_kenza_admin() AS is_kenza_admin)) with check (( SELECT is_kenza_admin() AS is_kenza_admin));
create policy "Kenza admins read AI usage events" on public."ai_usage_events" as permissive for select to authenticated using (( SELECT is_kenza_admin() AS is_kenza_admin));
create policy "Kenza admins read AI usage limits" on public."ai_usage_limits" as permissive for select to authenticated using (( SELECT is_kenza_admin() AS is_kenza_admin));
create policy "Kenza admins update AI usage limits" on public."ai_usage_limits" as permissive for update to authenticated using (( SELECT is_kenza_admin() AS is_kenza_admin)) with check (( SELECT is_kenza_admin() AS is_kenza_admin));
create policy "Kenza admins read AI usage settings" on public."ai_usage_settings" as permissive for select to authenticated using (( SELECT is_kenza_admin() AS is_kenza_admin));
create policy "Kenza admins update AI usage settings" on public."ai_usage_settings" as permissive for update to authenticated using (( SELECT is_kenza_admin() AS is_kenza_admin)) with check (( SELECT is_kenza_admin() AS is_kenza_admin));
create policy "Users manage their own auction watches" on public."auction_watches" as permissive for all to authenticated using ((( SELECT auth.uid() AS uid) = user_id)) with check ((( SELECT auth.uid() AS uid) = user_id));
create policy "Bundle order participants can read bundle lines" on public."bundle_order_items" as permissive for select to authenticated using ((EXISTS ( SELECT 1
   FROM bundle_orders b
  WHERE ((b.id = bundle_order_items.bundle_order_id) AND ((( SELECT auth.uid() AS uid) = b.buyer_id) OR (( SELECT auth.uid() AS uid) = b.seller_id))))));
create policy "Bundle order participants can read their bundle orders" on public."bundle_orders" as permissive for select to authenticated using (((( SELECT auth.uid() AS uid) = buyer_id) OR (( SELECT auth.uid() AS uid) = seller_id)));
create policy "Buyer can cancel pending bundle order" on public."bundle_orders" as permissive for update to authenticated using (((( SELECT auth.uid() AS uid) = buyer_id) AND (status = 'pending'::text))) with check (((( SELECT auth.uid() AS uid) = buyer_id) AND (status = 'cancelled'::text)));
create policy "Buyer can complete delivered bundle order" on public."bundle_orders" as permissive for update to authenticated using (((( SELECT auth.uid() AS uid) = buyer_id) AND (status = 'delivered'::text))) with check (((( SELECT auth.uid() AS uid) = buyer_id) AND (status = 'completed'::text)));
create policy "Seller can respond to pending or accepted bundle order" on public."bundle_orders" as permissive for update to authenticated using (((( SELECT auth.uid() AS uid) = seller_id) AND (status = ANY (ARRAY['pending'::text, 'accepted'::text])))) with check (((( SELECT auth.uid() AS uid) = seller_id) AND (status = ANY (ARRAY['accepted'::text, 'rejected'::text, 'delivered'::text]))));
create policy "Buyer can open protection claim during active window" on public."buyer_protection_claims" as permissive for insert to authenticated with check (((( SELECT auth.uid() AS uid) = buyer_id) AND (status = 'open'::text) AND (seller_fault_confirmed IS NULL) AND (return_shipping_fee_cents = 0) AND (return_shipping_payer IS NULL) AND (resolution_note IS NULL) AND (resolved_at IS NULL) AND (EXISTS ( SELECT 1
   FROM product_orders o
  WHERE ((o.id = buyer_protection_claims.order_id) AND (o.buyer_id = buyer_protection_claims.buyer_id) AND (o.seller_id = buyer_protection_claims.seller_id) AND (o.buyer_protection_selected = true) AND (o.protection_status = 'active'::text) AND (o.protection_expires_at >= now()) AND (o.status = 'completed'::text))))));
create policy "Order participants can read protection claims" on public."buyer_protection_claims" as permissive for select to authenticated using (((( SELECT auth.uid() AS uid) = buyer_id) OR (( SELECT auth.uid() AS uid) = seller_id)));
create policy "cart_items_delete_own" on public."cart_items" as permissive for delete to authenticated using ((user_id = ( SELECT auth.uid() AS uid)));
create policy "cart_items_insert_audience" on public."cart_items" as permissive for insert to authenticated with check (((user_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM (products p
     LEFT JOIN profiles u ON ((u.id = cart_items.user_id)))
  WHERE ((p.id = cart_items.product_id) AND (p.status = 'published'::text) AND ((p.owner_id = cart_items.user_id) OR (p.audience = 'all'::text) OR ((p.audience = 'women_only'::text) AND (u.gender = 'female'::text)) OR ((p.audience = 'men_only'::text) AND (u.gender = 'male'::text))))))));
create policy "cart_items_select_own" on public."cart_items" as permissive for select to authenticated using ((user_id = ( SELECT auth.uid() AS uid)));
create policy "cart_items_update_audience" on public."cart_items" as permissive for update to authenticated using ((user_id = ( SELECT auth.uid() AS uid))) with check (((user_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM (products p
     LEFT JOIN profiles u ON ((u.id = cart_items.user_id)))
  WHERE ((p.id = cart_items.product_id) AND (p.status = 'published'::text) AND ((p.owner_id = cart_items.user_id) OR (p.audience = 'all'::text) OR ((p.audience = 'women_only'::text) AND (u.gender = 'female'::text)) OR ((p.audience = 'men_only'::text) AND (u.gender = 'male'::text))))))));
create policy "Anyone can read active categories" on public."categories" as permissive for select to anon, authenticated using ((is_active = true));
create policy "Buyer can start conversation with product seller" on public."conversations" as permissive for insert to authenticated with check (((( SELECT auth.uid() AS uid) = buyer_id) AND (buyer_id <> seller_id) AND (EXISTS ( SELECT 1
   FROM (products p
     JOIN profiles buyer ON ((buyer.id = conversations.buyer_id)))
  WHERE ((p.id = conversations.product_id) AND (p.owner_id = conversations.seller_id) AND (p.status = 'published'::text) AND (buyer.gender IS NOT NULL) AND ((p.audience = 'all'::text) OR ((p.audience = 'women_only'::text) AND (buyer.gender = 'female'::text)) OR ((p.audience = 'men_only'::text) AND (buyer.gender = 'male'::text))))))));
create policy "Conversation participants can read conversations" on public."conversations" as permissive for select to authenticated using (((seller_id = ( SELECT auth.uid() AS uid)) OR ((buyer_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM (products p
     JOIN profiles buyer ON ((buyer.id = conversations.buyer_id)))
  WHERE ((p.id = conversations.product_id) AND ((p.audience = 'all'::text) OR ((p.audience = 'women_only'::text) AND (buyer.gender = 'female'::text)) OR ((p.audience = 'men_only'::text) AND (buyer.gender = 'male'::text)))))))));
create policy "Users manage own device tokens" on public."device_tokens" as permissive for all to authenticated using ((( SELECT auth.uid() AS uid) = user_id)) with check ((( SELECT auth.uid() AS uid) = user_id));
create policy "Users can add their own favorites" on public."favorites" as permissive for insert to authenticated with check (((( SELECT auth.uid() AS uid) = user_id) AND (EXISTS ( SELECT 1
   FROM (products p
     LEFT JOIN profiles u ON ((u.id = favorites.user_id)))
  WHERE ((p.id = favorites.product_id) AND (p.status = 'published'::text) AND ((p.owner_id = favorites.user_id) OR (p.audience = 'all'::text) OR ((p.audience = 'women_only'::text) AND (u.gender = 'female'::text)) OR ((p.audience = 'men_only'::text) AND (u.gender = 'male'::text))))))));
create policy "Users can remove their own favorites" on public."favorites" as permissive for delete to authenticated using ((( SELECT auth.uid() AS uid) = user_id));
create policy "Users can view their own favorites" on public."favorites" as permissive for select to authenticated using ((( SELECT auth.uid() AS uid) = user_id));
create policy "Kenza admins can review gender change requests" on public."gender_change_requests" as permissive for update to authenticated using (is_kenza_admin()) with check (is_kenza_admin());
create policy "Members and admins can read gender change requests" on public."gender_change_requests" as permissive for select to authenticated using (((member_id = ( SELECT auth.uid() AS uid)) OR is_kenza_admin()));
create policy "Members can submit own gender change requests" on public."gender_change_requests" as permissive for insert to authenticated with check (((member_id = ( SELECT auth.uid() AS uid)) AND (status = 'pending'::text) AND (reviewed_by IS NULL) AND (reviewed_at IS NULL) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = ( SELECT auth.uid() AS uid)) AND (p.gender = gender_change_requests.current_gender) AND (p.gender IS NOT NULL))))));
create policy "Users manage their own hidden finished transactions" on public."hidden_finished_transactions" as permissive for all to authenticated using ((( SELECT auth.uid() AS uid) = user_id)) with check ((( SELECT auth.uid() AS uid) = user_id));
create policy "Active members public profiles are readable" on public."member_public_profiles" as permissive for select to anon, authenticated using (is_active_member_profile(id));
create policy "Conversation participants can read messages" on public."messages" as permissive for select to authenticated using (((EXISTS ( SELECT 1
   FROM (conversations c
     JOIN products p ON (((p.id = c.product_id) AND (p.owner_id = c.seller_id))))
  WHERE ((c.id = messages.conversation_id) AND (c.seller_id = ( SELECT auth.uid() AS uid))))) OR (EXISTS ( SELECT 1
   FROM ((conversations c
     JOIN products p ON (((p.id = c.product_id) AND (p.owner_id = c.seller_id))))
     JOIN profiles buyer ON ((buyer.id = c.buyer_id)))
  WHERE ((c.id = messages.conversation_id) AND (c.buyer_id = ( SELECT auth.uid() AS uid)) AND ((p.audience = 'all'::text) OR ((p.audience = 'women_only'::text) AND (buyer.gender = 'female'::text)) OR ((p.audience = 'men_only'::text) AND (buyer.gender = 'male'::text))))))));
create policy "Participants can send messages as themselves" on public."messages" as permissive for insert to authenticated with check (((sender_id = ( SELECT auth.uid() AS uid)) AND ((EXISTS ( SELECT 1
   FROM (conversations c
     JOIN products p ON (((p.id = c.product_id) AND (p.owner_id = c.seller_id))))
  WHERE ((c.id = messages.conversation_id) AND (c.seller_id = ( SELECT auth.uid() AS uid))))) OR (EXISTS ( SELECT 1
   FROM ((conversations c
     JOIN products p ON (((p.id = c.product_id) AND (p.owner_id = c.seller_id))))
     JOIN profiles buyer ON ((buyer.id = c.buyer_id)))
  WHERE ((c.id = messages.conversation_id) AND (c.buyer_id = ( SELECT auth.uid() AS uid)) AND ((p.audience = 'all'::text) OR ((p.audience = 'women_only'::text) AND (buyer.gender = 'female'::text)) OR ((p.audience = 'men_only'::text) AND (buyer.gender = 'male'::text)))))))));
create policy "Recipients can mark messages as read" on public."messages" as permissive for update to authenticated using (((sender_id <> ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM conversations c
  WHERE ((c.id = messages.conversation_id) AND ((c.seller_id = ( SELECT auth.uid() AS uid)) OR (c.buyer_id = ( SELECT auth.uid() AS uid)))))))) with check (((sender_id <> ( SELECT auth.uid() AS uid)) AND (read_at IS NOT NULL) AND (EXISTS ( SELECT 1
   FROM conversations c
  WHERE ((c.id = messages.conversation_id) AND ((c.seller_id = ( SELECT auth.uid() AS uid)) OR (c.buyer_id = ( SELECT auth.uid() AS uid))))))));
create policy "Users can read own notifications" on public."notifications" as permissive for select to authenticated using ((( SELECT auth.uid() AS uid) = user_id));
create policy "Users can update own notification read state" on public."notifications" as permissive for update to authenticated using ((( SELECT auth.uid() AS uid) = user_id)) with check ((( SELECT auth.uid() AS uid) = user_id));
create policy "payments_select_order_participants" on public."payments" as permissive for select to authenticated using ((EXISTS ( SELECT 1
   FROM product_orders o
  WHERE ((o.id = payments.order_id) AND ((o.buyer_id = auth.uid()) OR (o.seller_id = auth.uid()))))));
create policy "Users can read their own Pro Seller requests or admins can read" on public."pro_seller_requests" as permissive for select to authenticated using (((user_id = ( SELECT auth.uid() AS uid)) OR is_kenza_admin()));
create policy "Members can add images to their own products" on public."product_images" as permissive for insert to authenticated with check ((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_images.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid))))));
create policy "Members can delete images of their own products" on public."product_images" as permissive for delete to authenticated using ((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_images.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid))))));
create policy "Members can update images of their own products" on public."product_images" as permissive for update to authenticated using ((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_images.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid)))))) with check ((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_images.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid))))));
create policy "Visitors and owners can read product images" on public."product_images" as permissive for select to anon, authenticated using ((EXISTS ( SELECT 1
   FROM (products p
     LEFT JOIN profiles u ON ((u.id = ( SELECT auth.uid() AS uid))))
  WHERE ((p.id = product_images.product_id) AND ((p.owner_id = ( SELECT auth.uid() AS uid)) OR ((p.status = 'published'::text) AND ((p.audience = 'all'::text) OR ((p.audience = 'women_only'::text) AND (u.gender = 'female'::text)) OR ((p.audience = 'men_only'::text) AND (u.gender = 'male'::text)))))))));
create policy "Buyer can withdraw pending offer" on public."product_offers" as permissive for update to authenticated using (((( SELECT auth.uid() AS uid) = buyer_id) AND (status = 'pending'::text))) with check (((( SELECT auth.uid() AS uid) = buyer_id) AND (status = 'withdrawn'::text)));
create policy "Buyers can create offers for published products" on public."product_offers" as permissive for insert to authenticated with check (((( SELECT auth.uid() AS uid) = buyer_id) AND (buyer_id <> seller_id) AND (EXISTS ( SELECT 1
   FROM (products p
     LEFT JOIN profiles buyer ON ((buyer.id = product_offers.buyer_id)))
  WHERE ((p.id = product_offers.product_id) AND (p.owner_id = product_offers.seller_id) AND (p.status = 'published'::text) AND ((p.audience = 'all'::text) OR ((p.audience = 'women_only'::text) AND (buyer.gender = 'female'::text)) OR ((p.audience = 'men_only'::text) AND (buyer.gender = 'male'::text))))))));
create policy "Offer participants can read their offers" on public."product_offers" as permissive for select to authenticated using (((( SELECT auth.uid() AS uid) = buyer_id) OR (( SELECT auth.uid() AS uid) = seller_id)));
create policy "Seller can respond to pending offer" on public."product_offers" as permissive for update to authenticated using (((( SELECT auth.uid() AS uid) = seller_id) AND (status = 'pending'::text))) with check (((( SELECT auth.uid() AS uid) = seller_id) AND (status = ANY (ARRAY['accepted'::text, 'rejected'::text]))));
create policy "Buyer can cancel pending order" on public."product_orders" as permissive for update to authenticated using (((( SELECT auth.uid() AS uid) = buyer_id) AND (status = 'pending'::text))) with check (((( SELECT auth.uid() AS uid) = buyer_id) AND (status = 'cancelled'::text)));
create policy "Buyer can complete delivered order" on public."product_orders" as permissive for update to authenticated using (((( SELECT auth.uid() AS uid) = buyer_id) AND (status = 'delivered'::text))) with check (((( SELECT auth.uid() AS uid) = buyer_id) AND (status = 'completed'::text)));
create policy "Order participants can read their orders" on public."product_orders" as permissive for select to authenticated using (((( SELECT auth.uid() AS uid) = buyer_id) OR (( SELECT auth.uid() AS uid) = seller_id)));
create policy "Seller can respond to pending or accepted order" on public."product_orders" as permissive for update to authenticated using (((( SELECT auth.uid() AS uid) = seller_id) AND (status = ANY (ARRAY['pending'::text, 'accepted'::text])))) with check (((( SELECT auth.uid() AS uid) = seller_id) AND (status = ANY (ARRAY['accepted'::text, 'rejected'::text, 'delivered'::text]))));
create policy "Product owners can delete pickup points" on public."product_pickup_points" as permissive for delete to authenticated using ((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_pickup_points.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid))))));
create policy "Product owners can insert pickup points" on public."product_pickup_points" as permissive for insert to authenticated with check ((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_pickup_points.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid))))));
create policy "Product owners can read pickup points" on public."product_pickup_points" as permissive for select to authenticated using ((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_pickup_points.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid))))));
create policy "Product owners can update pickup points" on public."product_pickup_points" as permissive for update to authenticated using ((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_pickup_points.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid)))))) with check ((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_pickup_points.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid))))));
create policy "pro seller owner deletes variants" on public."product_variants" as permissive for delete to authenticated using (((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_variants.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid))))) AND (EXISTS ( SELECT 1
   FROM account_roles r
  WHERE ((r.user_id = ( SELECT auth.uid() AS uid)) AND (r.role = 'pro_seller'::text) AND r.is_active)))));
create policy "pro seller owner inserts variants" on public."product_variants" as permissive for insert to authenticated with check (((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_variants.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid))))) AND (EXISTS ( SELECT 1
   FROM account_roles r
  WHERE ((r.user_id = ( SELECT auth.uid() AS uid)) AND (r.role = 'pro_seller'::text) AND r.is_active)))));
create policy "pro seller owner updates variants" on public."product_variants" as permissive for update to authenticated using (((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_variants.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid))))) AND (EXISTS ( SELECT 1
   FROM account_roles r
  WHERE ((r.user_id = ( SELECT auth.uid() AS uid)) AND (r.role = 'pro_seller'::text) AND r.is_active))))) with check (((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_variants.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid))))) AND (EXISTS ( SELECT 1
   FROM account_roles r
  WHERE ((r.user_id = ( SELECT auth.uid() AS uid)) AND (r.role = 'pro_seller'::text) AND r.is_active)))));
create policy "read variants of visible products" on public."product_variants" as permissive for select to anon, authenticated using ((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_variants.product_id) AND ((p.owner_id = ( SELECT auth.uid() AS uid)) OR ((p.status = 'published'::text) AND ((p.audience = 'all'::text) OR ((( SELECT auth.uid() AS uid) IS NOT NULL) AND (EXISTS ( SELECT 1
           FROM profiles pr
          WHERE ((pr.id = ( SELECT auth.uid() AS uid)) AND (((p.audience = 'women_only'::text) AND (pr.gender = 'female'::text)) OR ((p.audience = 'men_only'::text) AND (pr.gender = 'male'::text))))))))))))));
create policy "Members can create their own products" on public."products" as permissive for insert to authenticated with check (((owner_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = ( SELECT auth.uid() AS uid)) AND (p.gender IS NOT NULL) AND ((products.audience = 'all'::text) OR ((products.audience = 'women_only'::text) AND (p.gender = 'female'::text)) OR ((products.audience = 'men_only'::text) AND (p.gender = 'male'::text))))))));
create policy "Members can delete their own products" on public."products" as permissive for delete to authenticated using ((( SELECT auth.uid() AS uid) = owner_id));
create policy "Members can update their own products" on public."products" as permissive for update to authenticated using ((owner_id = ( SELECT auth.uid() AS uid))) with check (((owner_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = ( SELECT auth.uid() AS uid)) AND (p.gender IS NOT NULL) AND ((products.audience = 'all'::text) OR ((products.audience = 'women_only'::text) AND (p.gender = 'female'::text)) OR ((products.audience = 'men_only'::text) AND (p.gender = 'male'::text))))))));
create policy "Visitors and owners can read products" on public."products" as permissive for select to anon, authenticated using (((owner_id = ( SELECT auth.uid() AS uid)) OR ((status = 'published'::text) AND ((audience = 'all'::text) OR ((( SELECT auth.uid() AS uid) IS NOT NULL) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = ( SELECT auth.uid() AS uid)) AND (((products.audience = 'women_only'::text) AND (p.gender = 'female'::text)) OR ((products.audience = 'men_only'::text) AND (p.gender = 'male'::text)))))))))));
create policy "Members can create their own profile" on public."profiles" as permissive for insert to authenticated with check ((( SELECT auth.uid() AS uid) = id));
create policy "Members can read their own profile" on public."profiles" as permissive for select to authenticated using ((( SELECT auth.uid() AS uid) = id));
create policy "Members can update their own profile" on public."profiles" as permissive for update to authenticated using ((id = ( SELECT auth.uid() AS uid))) with check ((id = ( SELECT auth.uid() AS uid)));
create policy "Users manage their own saved searches" on public."saved_searches" as permissive for all to authenticated using ((( SELECT auth.uid() AS uid) = user_id)) with check ((( SELECT auth.uid() AS uid) = user_id));
create policy "Active search synonyms are readable" on public."search_synonyms" as permissive for select to anon, authenticated using (is_active);
create policy "Admins delete search synonyms" on public."search_synonyms" as permissive for delete to authenticated using (is_kenza_admin());
create policy "Admins insert search synonyms" on public."search_synonyms" as permissive for insert to authenticated with check (is_kenza_admin());
create policy "Admins update search synonyms" on public."search_synonyms" as permissive for update to authenticated using (is_kenza_admin()) with check (is_kenza_admin());
create policy "Anyone can read active bundle tiers" on public."seller_bundle_tiers" as permissive for select to authenticated using (((is_active = true) OR (seller_id = ( SELECT auth.uid() AS uid))));
create policy "Seller manages own bundle tiers" on public."seller_bundle_tiers" as permissive for all to authenticated using ((seller_id = ( SELECT auth.uid() AS uid))) with check ((seller_id = ( SELECT auth.uid() AS uid)));
create policy "Users manage their own follows" on public."seller_follows" as permissive for all to authenticated using ((( SELECT auth.uid() AS uid) = follower_id)) with check ((( SELECT auth.uid() AS uid) = follower_id));
create policy "Public can read confirmed-phone badge status" on public."seller_phone_badge_status" as permissive for select to anon, authenticated using (true);
create policy "Members can create their own seller pickup address" on public."seller_pickup_addresses" as permissive for insert to authenticated with check ((( SELECT auth.uid() AS uid) = user_id));
create policy "Members can delete their own seller pickup address" on public."seller_pickup_addresses" as permissive for delete to authenticated using ((( SELECT auth.uid() AS uid) = user_id));
create policy "Members can read their own seller pickup address" on public."seller_pickup_addresses" as permissive for select to authenticated using ((( SELECT auth.uid() AS uid) = user_id));
create policy "Members can update their own seller pickup address" on public."seller_pickup_addresses" as permissive for update to authenticated using ((( SELECT auth.uid() AS uid) = user_id)) with check ((( SELECT auth.uid() AS uid) = user_id));
create policy "Members can publish their own public area" on public."seller_public_locations" as permissive for insert to authenticated with check ((seller_id = ( SELECT auth.uid() AS uid)));
create policy "Members can remove their own public area" on public."seller_public_locations" as permissive for delete to authenticated using ((seller_id = ( SELECT auth.uid() AS uid)));
create policy "Members can update their own public area" on public."seller_public_locations" as permissive for update to authenticated using ((seller_id = ( SELECT auth.uid() AS uid))) with check ((seller_id = ( SELECT auth.uid() AS uid)));
create policy "Public can read voluntarily published seller areas" on public."seller_public_locations" as permissive for select to anon, authenticated using (true);
create policy "Admins can moderate seller reviews" on public."seller_reviews" as permissive for update to authenticated using (is_kenza_admin()) with check (is_kenza_admin());
create policy "Buyers can review their completed orders once" on public."seller_reviews" as permissive for insert to authenticated with check (((buyer_id = ( SELECT auth.uid() AS uid)) AND (status = 'published'::text) AND (EXISTS ( SELECT 1
   FROM product_orders o
  WHERE ((o.id = seller_reviews.order_id) AND (o.buyer_id = ( SELECT auth.uid() AS uid)) AND (o.seller_id = seller_reviews.seller_id) AND (o.status = 'completed'::text))))));
create policy "Public can read published seller reviews" on public."seller_reviews" as permissive for select to anon, authenticated using ((status = 'published'::text));
create policy "Review participants and admins can read review records" on public."seller_reviews" as permissive for select to authenticated using (((buyer_id = ( SELECT auth.uid() AS uid)) OR (seller_id = ( SELECT auth.uid() AS uid)) OR is_kenza_admin()));
create policy "Admins can review verification requests" on public."seller_verifications" as permissive for update to authenticated using (is_kenza_admin()) with check ((is_kenza_admin() AND (reviewed_by = ( SELECT auth.uid() AS uid)) AND (reviewed_at IS NOT NULL) AND (status = ANY (ARRAY['verified'::text, 'rejected'::text, 'revoked'::text]))));
create policy "Members and admins can read verification requests" on public."seller_verifications" as permissive for select to authenticated using (((seller_id = ( SELECT auth.uid() AS uid)) OR is_kenza_admin()));
create policy "Members can submit their own verification requests" on public."seller_verifications" as permissive for insert to authenticated with check (((seller_id = ( SELECT auth.uid() AS uid)) AND (status = 'pending'::text) AND (reviewed_at IS NULL) AND (reviewed_by IS NULL)));
create policy "Public can read verified seller badges" on public."seller_verifications" as permissive for select to anon, authenticated using ((status = 'verified'::text));
create policy "Kenza admins can delete service areas" on public."service_areas" as permissive for delete to authenticated using (is_kenza_admin());
create policy "Kenza admins can insert service areas" on public."service_areas" as permissive for insert to authenticated with check (is_kenza_admin());
create policy "Kenza admins can read all service areas" on public."service_areas" as permissive for select to authenticated using (is_kenza_admin());
create policy "Kenza admins can update service areas" on public."service_areas" as permissive for update to authenticated using (is_kenza_admin()) with check (is_kenza_admin());
create policy "Public can read active service areas" on public."service_areas" as permissive for select to anon, authenticated using ((is_active = true));
create policy "Active stores are public and owners or admins can read all" on public."stores" as permissive for select to anon, authenticated using (((status = 'active'::text) OR (owner_id = ( SELECT auth.uid() AS uid)) OR is_kenza_admin()));
create policy "Owners and admins can read all stores" on public."stores" as permissive for select to authenticated using (((owner_id = ( SELECT auth.uid() AS uid)) OR is_kenza_admin()));
create policy "Owners can update their store profile" on public."stores" as permissive for update to authenticated using (((owner_id = ( SELECT auth.uid() AS uid)) AND (is_kenza_admin() IS FALSE))) with check (((owner_id = ( SELECT auth.uid() AS uid)) AND (is_kenza_admin() IS FALSE)));
create policy "Public can read active stores" on public."stores" as permissive for select to anon, authenticated using ((status = 'active'::text));
create policy "Users manage their own blocks" on public."user_blocks" as permissive for all to authenticated using ((( SELECT auth.uid() AS uid) = blocker_id)) with check ((( SELECT auth.uid() AS uid) = blocker_id));
create policy "Members read own consent history" on public."user_consents" as permissive for select to authenticated using ((user_id = ( SELECT auth.uid() AS uid)));
create policy "Reporter and admins read reports" on public."user_reports" as permissive for select to authenticated using (((reporter_id = ( SELECT auth.uid() AS uid)) OR is_kenza_admin()));

-- ============================================================
-- Grants: جداول وviews وsequences (بعد سحب الافتراضي من public)
-- ============================================================

-- ملحوظة: الأدوار anon/authenticated/service_role بتاعة Supabase ولازم تكون موجودة.
revoke all on table public."account_deletion_requests" from public;
revoke all on table public."account_roles" from public;
revoke all on table public."admin_accounts" from public;
revoke all on table public."admin_actions" from public;
revoke all on table public."admin_user_data_access_log" from public;
revoke all on table public."ai_model_pricing" from public;
revoke all on table public."ai_usage_daily_summary" from public;
revoke all on table public."ai_usage_events" from public;
revoke all on table public."ai_usage_events_id_seq" from public;
revoke all on table public."ai_usage_limits" from public;
revoke all on table public."ai_usage_monthly_overview" from public;
revoke all on table public."ai_usage_settings" from public;
revoke all on table public."auction_audit_log" from public;
revoke all on table public."auction_audit_log_id_seq" from public;
revoke all on table public."auction_bids" from public;
revoke all on table public."auction_settings" from public;
revoke all on table public."auction_watches" from public;
revoke all on table public."bundle_order_items" from public;
revoke all on table public."bundle_orders" from public;
revoke all on table public."buyer_protection_claims" from public;
revoke all on table public."cart_items" from public;
revoke all on table public."categories" from public;
revoke all on table public."conversations" from public;
revoke all on table public."device_tokens" from public;
revoke all on table public."favorites" from public;
revoke all on table public."gender_change_requests" from public;
revoke all on table public."hidden_finished_transactions" from public;
revoke all on table public."member_public_profiles" from public;
revoke all on table public."messages" from public;
revoke all on table public."notifications" from public;
revoke all on table public."order_payment_summary" from public;
revoke all on table public."payment_attempts_needing_review" from public;
revoke all on table public."payment_webhook_events" from public;
revoke all on table public."payments" from public;
revoke all on table public."paymob_webhook_events" from public;
revoke all on table public."pro_seller_requests" from public;
revoke all on table public."product_auctions" from public;
revoke all on table public."product_images" from public;
revoke all on table public."product_moderation" from public;
revoke all on table public."product_offers" from public;
revoke all on table public."product_orders" from public;
revoke all on table public."product_pickup_points" from public;
revoke all on table public."product_variants" from public;
revoke all on table public."products" from public;
revoke all on table public."profiles" from public;
revoke all on table public."push_notification_deliveries" from public;
revoke all on table public."saved_searches" from public;
revoke all on table public."search_synonyms" from public;
revoke all on table public."seller_bundle_tiers" from public;
revoke all on table public."seller_follows" from public;
revoke all on table public."seller_invites" from public;
revoke all on table public."seller_phone_badge_status" from public;
revoke all on table public."seller_pickup_addresses" from public;
revoke all on table public."seller_public_badges" from public;
revoke all on table public."seller_public_locations" from public;
revoke all on table public."seller_public_reviews" from public;
revoke all on table public."seller_review_summaries" from public;
revoke all on table public."seller_reviews" from public;
revoke all on table public."seller_settlements" from public;
revoke all on table public."seller_verifications" from public;
revoke all on table public."service_areas" from public;
revoke all on table public."stores" from public;
revoke all on table public."user_blocks" from public;
revoke all on table public."user_consents" from public;
revoke all on table public."user_reports" from public;
grant delete on table public."account_deletion_requests" to "service_role";
grant update on table public."account_deletion_requests" to "service_role";
grant select on table public."account_deletion_requests" to "service_role";
grant insert on table public."account_deletion_requests" to "service_role";
grant select on table public."account_deletion_requests" to "authenticated";
grant maintain on table public."account_deletion_requests" to "service_role";
grant trigger on table public."account_deletion_requests" to "service_role";
grant references on table public."account_deletion_requests" to "service_role";
grant truncate on table public."account_deletion_requests" to "service_role";
grant insert on table public."account_roles" to "service_role";
grant select on table public."account_roles" to "service_role";
grant update on table public."account_roles" to "service_role";
grant delete on table public."account_roles" to "service_role";
grant truncate on table public."account_roles" to "service_role";
grant references on table public."account_roles" to "service_role";
grant trigger on table public."account_roles" to "service_role";
grant maintain on table public."account_roles" to "service_role";
grant select on table public."account_roles" to "authenticated";
grant insert on table public."admin_accounts" to "service_role";
grant select on table public."admin_accounts" to "service_role";
grant update on table public."admin_accounts" to "service_role";
grant delete on table public."admin_accounts" to "service_role";
grant truncate on table public."admin_accounts" to "service_role";
grant references on table public."admin_accounts" to "service_role";
grant trigger on table public."admin_accounts" to "service_role";
grant maintain on table public."admin_accounts" to "service_role";
grant select on table public."admin_accounts" to "authenticated";
grant insert on table public."admin_actions" to "service_role";
grant select on table public."admin_actions" to "service_role";
grant update on table public."admin_actions" to "service_role";
grant delete on table public."admin_actions" to "service_role";
grant truncate on table public."admin_actions" to "service_role";
grant references on table public."admin_actions" to "service_role";
grant trigger on table public."admin_actions" to "service_role";
grant maintain on table public."admin_actions" to "service_role";
grant select on table public."admin_actions" to "authenticated";
grant insert on table public."admin_user_data_access_log" to "service_role";
grant select on table public."admin_user_data_access_log" to "service_role";
grant update on table public."admin_user_data_access_log" to "service_role";
grant delete on table public."admin_user_data_access_log" to "service_role";
grant truncate on table public."admin_user_data_access_log" to "service_role";
grant references on table public."admin_user_data_access_log" to "service_role";
grant trigger on table public."admin_user_data_access_log" to "service_role";
grant maintain on table public."admin_user_data_access_log" to "service_role";
grant select on table public."admin_user_data_access_log" to "authenticated";
grant insert on table public."ai_model_pricing" to "service_role";
grant select on table public."ai_model_pricing" to "service_role";
grant update on table public."ai_model_pricing" to "service_role";
grant delete on table public."ai_model_pricing" to "service_role";
grant truncate on table public."ai_model_pricing" to "service_role";
grant references on table public."ai_model_pricing" to "service_role";
grant trigger on table public."ai_model_pricing" to "service_role";
grant maintain on table public."ai_model_pricing" to "service_role";
grant select on table public."ai_model_pricing" to "authenticated";
grant update on table public."ai_model_pricing" to "authenticated";
grant maintain on table public."ai_usage_daily_summary" to "authenticated";
grant maintain on table public."ai_usage_daily_summary" to "service_role";
grant trigger on table public."ai_usage_daily_summary" to "service_role";
grant references on table public."ai_usage_daily_summary" to "service_role";
grant truncate on table public."ai_usage_daily_summary" to "service_role";
grant delete on table public."ai_usage_daily_summary" to "service_role";
grant update on table public."ai_usage_daily_summary" to "service_role";
grant select on table public."ai_usage_daily_summary" to "service_role";
grant insert on table public."ai_usage_daily_summary" to "service_role";
grant trigger on table public."ai_usage_daily_summary" to "authenticated";
grant references on table public."ai_usage_daily_summary" to "authenticated";
grant truncate on table public."ai_usage_daily_summary" to "authenticated";
grant delete on table public."ai_usage_daily_summary" to "authenticated";
grant update on table public."ai_usage_daily_summary" to "authenticated";
grant select on table public."ai_usage_daily_summary" to "authenticated";
grant insert on table public."ai_usage_daily_summary" to "authenticated";
grant maintain on table public."ai_usage_daily_summary" to "anon";
grant trigger on table public."ai_usage_daily_summary" to "anon";
grant references on table public."ai_usage_daily_summary" to "anon";
grant truncate on table public."ai_usage_daily_summary" to "anon";
grant delete on table public."ai_usage_daily_summary" to "anon";
grant update on table public."ai_usage_daily_summary" to "anon";
grant select on table public."ai_usage_daily_summary" to "anon";
grant insert on table public."ai_usage_daily_summary" to "anon";
grant trigger on table public."ai_usage_events" to "service_role";
grant references on table public."ai_usage_events" to "service_role";
grant truncate on table public."ai_usage_events" to "service_role";
grant delete on table public."ai_usage_events" to "service_role";
grant update on table public."ai_usage_events" to "service_role";
grant select on table public."ai_usage_events" to "service_role";
grant insert on table public."ai_usage_events" to "service_role";
grant select on table public."ai_usage_events" to "authenticated";
grant maintain on table public."ai_usage_events" to "service_role";
grant select on table public."ai_usage_events_id_seq" to "service_role";
grant usage on table public."ai_usage_events_id_seq" to "authenticated";
grant update on table public."ai_usage_events_id_seq" to "authenticated";
grant select on table public."ai_usage_events_id_seq" to "authenticated";
grant usage on table public."ai_usage_events_id_seq" to "anon";
grant update on table public."ai_usage_events_id_seq" to "anon";
grant select on table public."ai_usage_events_id_seq" to "anon";
grant usage on table public."ai_usage_events_id_seq" to "service_role";
grant update on table public."ai_usage_events_id_seq" to "service_role";
grant select on table public."ai_usage_limits" to "authenticated";
grant insert on table public."ai_usage_limits" to "service_role";
grant select on table public."ai_usage_limits" to "service_role";
grant update on table public."ai_usage_limits" to "service_role";
grant delete on table public."ai_usage_limits" to "service_role";
grant truncate on table public."ai_usage_limits" to "service_role";
grant references on table public."ai_usage_limits" to "service_role";
grant trigger on table public."ai_usage_limits" to "service_role";
grant maintain on table public."ai_usage_limits" to "service_role";
grant update on table public."ai_usage_limits" to "authenticated";
grant truncate on table public."ai_usage_monthly_overview" to "service_role";
grant maintain on table public."ai_usage_monthly_overview" to "service_role";
grant trigger on table public."ai_usage_monthly_overview" to "service_role";
grant references on table public."ai_usage_monthly_overview" to "service_role";
grant delete on table public."ai_usage_monthly_overview" to "service_role";
grant update on table public."ai_usage_monthly_overview" to "service_role";
grant select on table public."ai_usage_monthly_overview" to "service_role";
grant insert on table public."ai_usage_monthly_overview" to "service_role";
grant maintain on table public."ai_usage_monthly_overview" to "authenticated";
grant trigger on table public."ai_usage_monthly_overview" to "authenticated";
grant references on table public."ai_usage_monthly_overview" to "authenticated";
grant truncate on table public."ai_usage_monthly_overview" to "authenticated";
grant delete on table public."ai_usage_monthly_overview" to "authenticated";
grant update on table public."ai_usage_monthly_overview" to "authenticated";
grant select on table public."ai_usage_monthly_overview" to "authenticated";
grant insert on table public."ai_usage_monthly_overview" to "authenticated";
grant maintain on table public."ai_usage_monthly_overview" to "anon";
grant trigger on table public."ai_usage_monthly_overview" to "anon";
grant references on table public."ai_usage_monthly_overview" to "anon";
grant truncate on table public."ai_usage_monthly_overview" to "anon";
grant delete on table public."ai_usage_monthly_overview" to "anon";
grant update on table public."ai_usage_monthly_overview" to "anon";
grant select on table public."ai_usage_monthly_overview" to "anon";
grant insert on table public."ai_usage_monthly_overview" to "anon";
grant references on table public."ai_usage_settings" to "service_role";
grant update on table public."ai_usage_settings" to "authenticated";
grant select on table public."ai_usage_settings" to "authenticated";
grant maintain on table public."ai_usage_settings" to "service_role";
grant trigger on table public."ai_usage_settings" to "service_role";
grant insert on table public."ai_usage_settings" to "service_role";
grant select on table public."ai_usage_settings" to "service_role";
grant update on table public."ai_usage_settings" to "service_role";
grant delete on table public."ai_usage_settings" to "service_role";
grant truncate on table public."ai_usage_settings" to "service_role";
grant truncate on table public."auction_audit_log" to "service_role";
grant update on table public."auction_audit_log" to "service_role";
grant delete on table public."auction_audit_log" to "service_role";
grant references on table public."auction_audit_log" to "service_role";
grant trigger on table public."auction_audit_log" to "service_role";
grant maintain on table public."auction_audit_log" to "service_role";
grant select on table public."auction_audit_log" to "service_role";
grant insert on table public."auction_audit_log" to "service_role";
grant usage on table public."auction_audit_log_id_seq" to "anon";
grant update on table public."auction_audit_log_id_seq" to "anon";
grant select on table public."auction_audit_log_id_seq" to "anon";
grant select on table public."auction_audit_log_id_seq" to "service_role";
grant update on table public."auction_audit_log_id_seq" to "service_role";
grant usage on table public."auction_audit_log_id_seq" to "service_role";
grant select on table public."auction_audit_log_id_seq" to "authenticated";
grant update on table public."auction_audit_log_id_seq" to "authenticated";
grant usage on table public."auction_audit_log_id_seq" to "authenticated";
grant references on table public."auction_bids" to "service_role";
grant maintain on table public."auction_bids" to "service_role";
grant insert on table public."auction_bids" to "service_role";
grant select on table public."auction_bids" to "service_role";
grant update on table public."auction_bids" to "service_role";
grant delete on table public."auction_bids" to "service_role";
grant truncate on table public."auction_bids" to "service_role";
grant trigger on table public."auction_bids" to "service_role";
grant update on table public."auction_settings" to "service_role";
grant select on table public."auction_settings" to "service_role";
grant maintain on table public."auction_settings" to "service_role";
grant trigger on table public."auction_settings" to "service_role";
grant references on table public."auction_settings" to "service_role";
grant insert on table public."auction_settings" to "service_role";
grant truncate on table public."auction_settings" to "service_role";
grant delete on table public."auction_settings" to "service_role";
grant delete on table public."auction_watches" to "service_role";
grant maintain on table public."auction_watches" to "service_role";
grant trigger on table public."auction_watches" to "service_role";
grant references on table public."auction_watches" to "service_role";
grant truncate on table public."auction_watches" to "service_role";
grant update on table public."auction_watches" to "service_role";
grant select on table public."auction_watches" to "service_role";
grant insert on table public."auction_watches" to "service_role";
grant maintain on table public."auction_watches" to "authenticated";
grant trigger on table public."auction_watches" to "authenticated";
grant references on table public."auction_watches" to "authenticated";
grant truncate on table public."auction_watches" to "authenticated";
grant delete on table public."auction_watches" to "authenticated";
grant update on table public."auction_watches" to "authenticated";
grant select on table public."auction_watches" to "authenticated";
grant insert on table public."auction_watches" to "authenticated";
grant maintain on table public."bundle_order_items" to "service_role";
grant select on table public."bundle_order_items" to "service_role";
grant insert on table public."bundle_order_items" to "service_role";
grant trigger on table public."bundle_order_items" to "service_role";
grant update on table public."bundle_order_items" to "service_role";
grant delete on table public."bundle_order_items" to "service_role";
grant truncate on table public."bundle_order_items" to "service_role";
grant references on table public."bundle_order_items" to "service_role";
grant select on table public."bundle_order_items" to "authenticated";
grant trigger on table public."bundle_orders" to "service_role";
grant insert on table public."bundle_orders" to "service_role";
grant select on table public."bundle_orders" to "service_role";
grant update on table public."bundle_orders" to "service_role";
grant delete on table public."bundle_orders" to "service_role";
grant truncate on table public."bundle_orders" to "service_role";
grant references on table public."bundle_orders" to "service_role";
grant maintain on table public."bundle_orders" to "service_role";
grant select on table public."bundle_orders" to "authenticated";
grant delete on table public."buyer_protection_claims" to "service_role";
grant insert on table public."buyer_protection_claims" to "service_role";
grant select on table public."buyer_protection_claims" to "service_role";
grant update on table public."buyer_protection_claims" to "service_role";
grant select on table public."buyer_protection_claims" to "authenticated";
grant maintain on table public."buyer_protection_claims" to "service_role";
grant trigger on table public."buyer_protection_claims" to "service_role";
grant references on table public."buyer_protection_claims" to "service_role";
grant truncate on table public."buyer_protection_claims" to "service_role";
grant maintain on table public."cart_items" to "service_role";
grant delete on table public."cart_items" to "service_role";
grant truncate on table public."cart_items" to "service_role";
grant references on table public."cart_items" to "service_role";
grant trigger on table public."cart_items" to "service_role";
grant select on table public."cart_items" to "authenticated";
grant delete on table public."cart_items" to "authenticated";
grant insert on table public."cart_items" to "service_role";
grant select on table public."cart_items" to "service_role";
grant update on table public."cart_items" to "service_role";
grant references on table public."categories" to "service_role";
grant truncate on table public."categories" to "service_role";
grant delete on table public."categories" to "service_role";
grant maintain on table public."categories" to "service_role";
grant update on table public."categories" to "service_role";
grant select on table public."categories" to "service_role";
grant insert on table public."categories" to "service_role";
grant select on table public."categories" to "anon";
grant select on table public."categories" to "authenticated";
grant trigger on table public."categories" to "service_role";
grant references on table public."conversations" to "service_role";
grant truncate on table public."conversations" to "service_role";
grant delete on table public."conversations" to "service_role";
grant update on table public."conversations" to "service_role";
grant select on table public."conversations" to "service_role";
grant insert on table public."conversations" to "service_role";
grant maintain on table public."conversations" to "authenticated";
grant trigger on table public."conversations" to "authenticated";
grant references on table public."conversations" to "authenticated";
grant truncate on table public."conversations" to "authenticated";
grant delete on table public."conversations" to "authenticated";
grant update on table public."conversations" to "authenticated";
grant select on table public."conversations" to "authenticated";
grant insert on table public."conversations" to "authenticated";
grant trigger on table public."conversations" to "service_role";
grant maintain on table public."conversations" to "service_role";
grant insert on table public."device_tokens" to "authenticated";
grant delete on table public."device_tokens" to "service_role";
grant references on table public."device_tokens" to "service_role";
grant truncate on table public."device_tokens" to "service_role";
grant maintain on table public."device_tokens" to "service_role";
grant trigger on table public."device_tokens" to "service_role";
grant insert on table public."device_tokens" to "service_role";
grant select on table public."device_tokens" to "service_role";
grant delete on table public."device_tokens" to "authenticated";
grant update on table public."device_tokens" to "authenticated";
grant update on table public."device_tokens" to "service_role";
grant select on table public."device_tokens" to "authenticated";
grant insert on table public."favorites" to "service_role";
grant maintain on table public."favorites" to "authenticated";
grant select on table public."favorites" to "authenticated";
grant references on table public."favorites" to "authenticated";
grant trigger on table public."favorites" to "authenticated";
grant truncate on table public."favorites" to "authenticated";
grant delete on table public."favorites" to "authenticated";
grant update on table public."favorites" to "authenticated";
grant maintain on table public."favorites" to "service_role";
grant trigger on table public."favorites" to "service_role";
grant references on table public."favorites" to "service_role";
grant insert on table public."favorites" to "authenticated";
grant truncate on table public."favorites" to "service_role";
grant delete on table public."favorites" to "service_role";
grant update on table public."favorites" to "service_role";
grant select on table public."favorites" to "service_role";
grant select on table public."gender_change_requests" to "anon";
grant insert on table public."gender_change_requests" to "anon";
grant update on table public."gender_change_requests" to "anon";
grant delete on table public."gender_change_requests" to "anon";
grant truncate on table public."gender_change_requests" to "anon";
grant references on table public."gender_change_requests" to "anon";
grant trigger on table public."gender_change_requests" to "anon";
grant maintain on table public."gender_change_requests" to "anon";
grant insert on table public."gender_change_requests" to "authenticated";
grant select on table public."gender_change_requests" to "authenticated";
grant update on table public."gender_change_requests" to "authenticated";
grant delete on table public."gender_change_requests" to "authenticated";
grant truncate on table public."gender_change_requests" to "authenticated";
grant references on table public."gender_change_requests" to "authenticated";
grant trigger on table public."gender_change_requests" to "authenticated";
grant maintain on table public."gender_change_requests" to "authenticated";
grant insert on table public."gender_change_requests" to "service_role";
grant select on table public."gender_change_requests" to "service_role";
grant update on table public."gender_change_requests" to "service_role";
grant delete on table public."gender_change_requests" to "service_role";
grant truncate on table public."gender_change_requests" to "service_role";
grant references on table public."gender_change_requests" to "service_role";
grant trigger on table public."gender_change_requests" to "service_role";
grant maintain on table public."gender_change_requests" to "service_role";
grant select on table public."hidden_finished_transactions" to "authenticated";
grant insert on table public."hidden_finished_transactions" to "authenticated";
grant trigger on table public."hidden_finished_transactions" to "service_role";
grant maintain on table public."hidden_finished_transactions" to "service_role";
grant references on table public."hidden_finished_transactions" to "service_role";
grant truncate on table public."hidden_finished_transactions" to "service_role";
grant delete on table public."hidden_finished_transactions" to "service_role";
grant update on table public."hidden_finished_transactions" to "service_role";
grant select on table public."hidden_finished_transactions" to "service_role";
grant insert on table public."hidden_finished_transactions" to "service_role";
grant maintain on table public."hidden_finished_transactions" to "authenticated";
grant trigger on table public."hidden_finished_transactions" to "authenticated";
grant references on table public."hidden_finished_transactions" to "authenticated";
grant truncate on table public."hidden_finished_transactions" to "authenticated";
grant delete on table public."hidden_finished_transactions" to "authenticated";
grant update on table public."hidden_finished_transactions" to "authenticated";
grant update on table public."member_public_profiles" to "service_role";
grant insert on table public."member_public_profiles" to "service_role";
grant select on table public."member_public_profiles" to "authenticated";
grant select on table public."member_public_profiles" to "anon";
grant maintain on table public."member_public_profiles" to "service_role";
grant trigger on table public."member_public_profiles" to "service_role";
grant references on table public."member_public_profiles" to "service_role";
grant truncate on table public."member_public_profiles" to "service_role";
grant delete on table public."member_public_profiles" to "service_role";
grant select on table public."member_public_profiles" to "service_role";
grant maintain on table public."messages" to "authenticated";
grant trigger on table public."messages" to "authenticated";
grant references on table public."messages" to "authenticated";
grant truncate on table public."messages" to "authenticated";
grant delete on table public."messages" to "authenticated";
grant select on table public."messages" to "authenticated";
grant insert on table public."messages" to "authenticated";
grant maintain on table public."messages" to "service_role";
grant trigger on table public."messages" to "service_role";
grant references on table public."messages" to "service_role";
grant truncate on table public."messages" to "service_role";
grant delete on table public."messages" to "service_role";
grant update on table public."messages" to "service_role";
grant select on table public."messages" to "service_role";
grant insert on table public."messages" to "service_role";
grant delete on table public."notifications" to "authenticated";
grant references on table public."notifications" to "authenticated";
grant maintain on table public."notifications" to "service_role";
grant trigger on table public."notifications" to "service_role";
grant references on table public."notifications" to "service_role";
grant truncate on table public."notifications" to "service_role";
grant delete on table public."notifications" to "service_role";
grant update on table public."notifications" to "service_role";
grant select on table public."notifications" to "service_role";
grant insert on table public."notifications" to "service_role";
grant maintain on table public."notifications" to "authenticated";
grant trigger on table public."notifications" to "authenticated";
grant insert on table public."notifications" to "authenticated";
grant select on table public."notifications" to "authenticated";
grant update on table public."notifications" to "authenticated";
grant truncate on table public."notifications" to "authenticated";
grant select on table public."order_payment_summary" to "authenticated";
grant select on table public."payment_attempts_needing_review" to "service_role";
grant select on table public."payment_webhook_events" to "service_role";
grant truncate on table public."payment_webhook_events" to "service_role";
grant update on table public."payment_webhook_events" to "service_role";
grant insert on table public."payment_webhook_events" to "service_role";
grant maintain on table public."payment_webhook_events" to "service_role";
grant trigger on table public."payment_webhook_events" to "service_role";
grant references on table public."payment_webhook_events" to "service_role";
grant delete on table public."payment_webhook_events" to "service_role";
grant update on table public."payments" to "service_role";
grant select on table public."payments" to "service_role";
grant insert on table public."payments" to "service_role";
grant select on table public."paymob_webhook_events" to "service_role";
grant insert on table public."paymob_webhook_events" to "service_role";
grant maintain on table public."pro_seller_requests" to "service_role";
grant select on table public."pro_seller_requests" to "authenticated";
grant insert on table public."pro_seller_requests" to "service_role";
grant select on table public."pro_seller_requests" to "service_role";
grant update on table public."pro_seller_requests" to "service_role";
grant delete on table public."pro_seller_requests" to "service_role";
grant truncate on table public."pro_seller_requests" to "service_role";
grant references on table public."pro_seller_requests" to "service_role";
grant trigger on table public."pro_seller_requests" to "service_role";
grant update on table public."product_auctions" to "service_role";
grant select on table public."product_auctions" to "service_role";
grant insert on table public."product_auctions" to "service_role";
grant truncate on table public."product_auctions" to "service_role";
grant references on table public."product_auctions" to "service_role";
grant trigger on table public."product_auctions" to "service_role";
grant maintain on table public."product_auctions" to "service_role";
grant delete on table public."product_auctions" to "service_role";
grant references on table public."product_images" to "service_role";
grant truncate on table public."product_images" to "service_role";
grant delete on table public."product_images" to "service_role";
grant insert on table public."product_images" to "service_role";
grant select on table public."product_images" to "service_role";
grant update on table public."product_images" to "service_role";
grant update on table public."product_images" to "authenticated";
grant select on table public."product_images" to "authenticated";
grant insert on table public."product_images" to "authenticated";
grant select on table public."product_images" to "anon";
grant delete on table public."product_images" to "authenticated";
grant maintain on table public."product_images" to "service_role";
grant trigger on table public."product_images" to "service_role";
grant insert on table public."product_moderation" to "service_role";
grant select on table public."product_moderation" to "service_role";
grant update on table public."product_moderation" to "service_role";
grant delete on table public."product_moderation" to "service_role";
grant truncate on table public."product_moderation" to "service_role";
grant references on table public."product_moderation" to "service_role";
grant trigger on table public."product_moderation" to "service_role";
grant maintain on table public."product_moderation" to "service_role";
grant update on table public."product_offers" to "service_role";
grant select on table public."product_offers" to "authenticated";
grant references on table public."product_offers" to "authenticated";
grant trigger on table public."product_offers" to "authenticated";
grant maintain on table public."product_offers" to "authenticated";
grant insert on table public."product_offers" to "service_role";
grant select on table public."product_offers" to "service_role";
grant insert on table public."product_offers" to "authenticated";
grant delete on table public."product_offers" to "service_role";
grant truncate on table public."product_offers" to "service_role";
grant references on table public."product_offers" to "service_role";
grant trigger on table public."product_offers" to "service_role";
grant maintain on table public."product_offers" to "service_role";
grant insert on table public."product_orders" to "service_role";
grant delete on table public."product_orders" to "service_role";
grant update on table public."product_orders" to "service_role";
grant select on table public."product_orders" to "service_role";
grant insert on table public."product_orders" to "authenticated";
grant select on table public."product_orders" to "authenticated";
grant references on table public."product_orders" to "authenticated";
grant trigger on table public."product_orders" to "authenticated";
grant maintain on table public."product_orders" to "authenticated";
grant maintain on table public."product_orders" to "service_role";
grant trigger on table public."product_orders" to "service_role";
grant references on table public."product_orders" to "service_role";
grant truncate on table public."product_orders" to "service_role";
grant delete on table public."product_pickup_points" to "service_role";
grant insert on table public."product_pickup_points" to "service_role";
grant delete on table public."product_pickup_points" to "authenticated";
grant update on table public."product_pickup_points" to "authenticated";
grant update on table public."product_pickup_points" to "service_role";
grant select on table public."product_pickup_points" to "authenticated";
grant insert on table public."product_pickup_points" to "authenticated";
grant select on table public."product_pickup_points" to "service_role";
grant references on table public."product_variants" to "service_role";
grant maintain on table public."product_variants" to "service_role";
grant select on table public."product_variants" to "anon";
grant references on table public."product_variants" to "anon";
grant trigger on table public."product_variants" to "anon";
grant maintain on table public."product_variants" to "anon";
grant insert on table public."product_variants" to "authenticated";
grant select on table public."product_variants" to "authenticated";
grant update on table public."product_variants" to "authenticated";
grant delete on table public."product_variants" to "authenticated";
grant references on table public."product_variants" to "authenticated";
grant trigger on table public."product_variants" to "authenticated";
grant maintain on table public."product_variants" to "authenticated";
grant insert on table public."product_variants" to "service_role";
grant select on table public."product_variants" to "service_role";
grant update on table public."product_variants" to "service_role";
grant delete on table public."product_variants" to "service_role";
grant truncate on table public."product_variants" to "service_role";
grant trigger on table public."product_variants" to "service_role";
grant maintain on table public."products" to "service_role";
grant trigger on table public."products" to "service_role";
grant references on table public."products" to "service_role";
grant truncate on table public."products" to "service_role";
grant delete on table public."products" to "service_role";
grant update on table public."products" to "service_role";
grant select on table public."products" to "service_role";
grant insert on table public."products" to "service_role";
grant select on table public."products" to "anon";
grant delete on table public."products" to "authenticated";
grant update on table public."products" to "authenticated";
grant select on table public."products" to "authenticated";
grant insert on table public."products" to "authenticated";
grant update on table public."profiles" to "service_role";
grant truncate on table public."profiles" to "service_role";
grant select on table public."profiles" to "anon";
grant select on table public."profiles" to "authenticated";
grant maintain on table public."profiles" to "service_role";
grant trigger on table public."profiles" to "service_role";
grant references on table public."profiles" to "service_role";
grant insert on table public."profiles" to "service_role";
grant select on table public."profiles" to "service_role";
grant delete on table public."profiles" to "service_role";
grant update on table public."push_notification_deliveries" to "service_role";
grant trigger on table public."push_notification_deliveries" to "service_role";
grant references on table public."push_notification_deliveries" to "service_role";
grant truncate on table public."push_notification_deliveries" to "service_role";
grant delete on table public."push_notification_deliveries" to "service_role";
grant select on table public."push_notification_deliveries" to "service_role";
grant insert on table public."push_notification_deliveries" to "service_role";
grant maintain on table public."push_notification_deliveries" to "service_role";
grant insert on table public."saved_searches" to "authenticated";
grant select on table public."saved_searches" to "authenticated";
grant update on table public."saved_searches" to "authenticated";
grant delete on table public."saved_searches" to "authenticated";
grant truncate on table public."saved_searches" to "authenticated";
grant references on table public."saved_searches" to "authenticated";
grant trigger on table public."saved_searches" to "authenticated";
grant maintain on table public."saved_searches" to "authenticated";
grant insert on table public."saved_searches" to "service_role";
grant select on table public."saved_searches" to "service_role";
grant update on table public."saved_searches" to "service_role";
grant delete on table public."saved_searches" to "service_role";
grant truncate on table public."saved_searches" to "service_role";
grant references on table public."saved_searches" to "service_role";
grant trigger on table public."saved_searches" to "service_role";
grant maintain on table public."saved_searches" to "service_role";
grant references on table public."search_synonyms" to "anon";
grant maintain on table public."search_synonyms" to "service_role";
grant trigger on table public."search_synonyms" to "service_role";
grant references on table public."search_synonyms" to "service_role";
grant truncate on table public."search_synonyms" to "service_role";
grant delete on table public."search_synonyms" to "service_role";
grant update on table public."search_synonyms" to "service_role";
grant select on table public."search_synonyms" to "service_role";
grant insert on table public."search_synonyms" to "service_role";
grant maintain on table public."search_synonyms" to "authenticated";
grant trigger on table public."search_synonyms" to "authenticated";
grant references on table public."search_synonyms" to "authenticated";
grant truncate on table public."search_synonyms" to "authenticated";
grant delete on table public."search_synonyms" to "authenticated";
grant update on table public."search_synonyms" to "authenticated";
grant select on table public."search_synonyms" to "authenticated";
grant insert on table public."search_synonyms" to "authenticated";
grant maintain on table public."search_synonyms" to "anon";
grant trigger on table public."search_synonyms" to "anon";
grant truncate on table public."search_synonyms" to "anon";
grant delete on table public."search_synonyms" to "anon";
grant update on table public."search_synonyms" to "anon";
grant select on table public."search_synonyms" to "anon";
grant insert on table public."search_synonyms" to "anon";
grant truncate on table public."seller_bundle_tiers" to "service_role";
grant references on table public."seller_bundle_tiers" to "service_role";
grant trigger on table public."seller_bundle_tiers" to "service_role";
grant maintain on table public."seller_bundle_tiers" to "service_role";
grant insert on table public."seller_bundle_tiers" to "service_role";
grant select on table public."seller_bundle_tiers" to "service_role";
grant delete on table public."seller_bundle_tiers" to "authenticated";
grant select on table public."seller_bundle_tiers" to "authenticated";
grant update on table public."seller_bundle_tiers" to "service_role";
grant delete on table public."seller_bundle_tiers" to "service_role";
grant maintain on table public."seller_follows" to "authenticated";
grant select on table public."seller_follows" to "service_role";
grant update on table public."seller_follows" to "service_role";
grant delete on table public."seller_follows" to "service_role";
grant truncate on table public."seller_follows" to "service_role";
grant insert on table public."seller_follows" to "authenticated";
grant maintain on table public."seller_follows" to "service_role";
grant trigger on table public."seller_follows" to "service_role";
grant references on table public."seller_follows" to "service_role";
grant delete on table public."seller_follows" to "authenticated";
grant update on table public."seller_follows" to "authenticated";
grant select on table public."seller_follows" to "authenticated";
grant truncate on table public."seller_follows" to "authenticated";
grant references on table public."seller_follows" to "authenticated";
grant trigger on table public."seller_follows" to "authenticated";
grant insert on table public."seller_follows" to "service_role";
grant maintain on table public."seller_invites" to "service_role";
grant trigger on table public."seller_invites" to "service_role";
grant references on table public."seller_invites" to "service_role";
grant truncate on table public."seller_invites" to "service_role";
grant delete on table public."seller_invites" to "service_role";
grant update on table public."seller_invites" to "service_role";
grant select on table public."seller_invites" to "service_role";
grant insert on table public."seller_invites" to "service_role";
grant references on table public."seller_phone_badge_status" to "service_role";
grant select on table public."seller_phone_badge_status" to "authenticated";
grant select on table public."seller_phone_badge_status" to "anon";
grant maintain on table public."seller_phone_badge_status" to "service_role";
grant trigger on table public."seller_phone_badge_status" to "service_role";
grant truncate on table public."seller_phone_badge_status" to "service_role";
grant delete on table public."seller_phone_badge_status" to "service_role";
grant update on table public."seller_phone_badge_status" to "service_role";
grant select on table public."seller_phone_badge_status" to "service_role";
grant insert on table public."seller_phone_badge_status" to "service_role";
grant maintain on table public."seller_pickup_addresses" to "authenticated";
grant insert on table public."seller_pickup_addresses" to "service_role";
grant select on table public."seller_pickup_addresses" to "service_role";
grant update on table public."seller_pickup_addresses" to "service_role";
grant delete on table public."seller_pickup_addresses" to "service_role";
grant truncate on table public."seller_pickup_addresses" to "service_role";
grant references on table public."seller_pickup_addresses" to "service_role";
grant trigger on table public."seller_pickup_addresses" to "service_role";
grant maintain on table public."seller_pickup_addresses" to "service_role";
grant insert on table public."seller_pickup_addresses" to "authenticated";
grant select on table public."seller_pickup_addresses" to "authenticated";
grant update on table public."seller_pickup_addresses" to "authenticated";
grant delete on table public."seller_pickup_addresses" to "authenticated";
grant truncate on table public."seller_pickup_addresses" to "authenticated";
grant references on table public."seller_pickup_addresses" to "authenticated";
grant trigger on table public."seller_pickup_addresses" to "authenticated";
grant delete on table public."seller_public_badges" to "anon";
grant truncate on table public."seller_public_badges" to "authenticated";
grant references on table public."seller_public_badges" to "authenticated";
grant update on table public."seller_public_badges" to "service_role";
grant delete on table public."seller_public_badges" to "service_role";
grant truncate on table public."seller_public_badges" to "service_role";
grant references on table public."seller_public_badges" to "service_role";
grant maintain on table public."seller_public_badges" to "service_role";
grant trigger on table public."seller_public_badges" to "service_role";
grant select on table public."seller_public_badges" to "authenticated";
grant insert on table public."seller_public_badges" to "authenticated";
grant maintain on table public."seller_public_badges" to "anon";
grant trigger on table public."seller_public_badges" to "anon";
grant references on table public."seller_public_badges" to "anon";
grant truncate on table public."seller_public_badges" to "anon";
grant update on table public."seller_public_badges" to "authenticated";
grant delete on table public."seller_public_badges" to "authenticated";
grant insert on table public."seller_public_badges" to "service_role";
grant maintain on table public."seller_public_badges" to "authenticated";
grant select on table public."seller_public_badges" to "service_role";
grant trigger on table public."seller_public_badges" to "authenticated";
grant insert on table public."seller_public_badges" to "anon";
grant select on table public."seller_public_badges" to "anon";
grant update on table public."seller_public_badges" to "anon";
grant update on table public."seller_public_locations" to "authenticated";
grant select on table public."seller_public_locations" to "authenticated";
grant insert on table public."seller_public_locations" to "authenticated";
grant select on table public."seller_public_locations" to "anon";
grant maintain on table public."seller_public_locations" to "service_role";
grant trigger on table public."seller_public_locations" to "service_role";
grant references on table public."seller_public_locations" to "service_role";
grant truncate on table public."seller_public_locations" to "service_role";
grant delete on table public."seller_public_locations" to "service_role";
grant update on table public."seller_public_locations" to "service_role";
grant select on table public."seller_public_locations" to "service_role";
grant insert on table public."seller_public_locations" to "service_role";
grant delete on table public."seller_public_locations" to "authenticated";
grant delete on table public."seller_public_reviews" to "authenticated";
grant maintain on table public."seller_public_reviews" to "anon";
grant trigger on table public."seller_public_reviews" to "anon";
grant references on table public."seller_public_reviews" to "anon";
grant truncate on table public."seller_public_reviews" to "anon";
grant truncate on table public."seller_public_reviews" to "authenticated";
grant references on table public."seller_public_reviews" to "authenticated";
grant trigger on table public."seller_public_reviews" to "authenticated";
grant maintain on table public."seller_public_reviews" to "authenticated";
grant insert on table public."seller_public_reviews" to "service_role";
grant select on table public."seller_public_reviews" to "service_role";
grant update on table public."seller_public_reviews" to "service_role";
grant insert on table public."seller_public_reviews" to "authenticated";
grant select on table public."seller_public_reviews" to "authenticated";
grant delete on table public."seller_public_reviews" to "service_role";
grant delete on table public."seller_public_reviews" to "anon";
grant update on table public."seller_public_reviews" to "anon";
grant references on table public."seller_public_reviews" to "service_role";
grant truncate on table public."seller_public_reviews" to "service_role";
grant trigger on table public."seller_public_reviews" to "service_role";
grant maintain on table public."seller_public_reviews" to "service_role";
grant select on table public."seller_public_reviews" to "anon";
grant insert on table public."seller_public_reviews" to "anon";
grant update on table public."seller_public_reviews" to "authenticated";
grant trigger on table public."seller_review_summaries" to "service_role";
grant delete on table public."seller_review_summaries" to "authenticated";
grant update on table public."seller_review_summaries" to "authenticated";
grant select on table public."seller_review_summaries" to "authenticated";
grant insert on table public."seller_review_summaries" to "authenticated";
grant maintain on table public."seller_review_summaries" to "anon";
grant trigger on table public."seller_review_summaries" to "anon";
grant references on table public."seller_review_summaries" to "anon";
grant truncate on table public."seller_review_summaries" to "anon";
grant delete on table public."seller_review_summaries" to "anon";
grant update on table public."seller_review_summaries" to "anon";
grant select on table public."seller_review_summaries" to "anon";
grant insert on table public."seller_review_summaries" to "anon";
grant truncate on table public."seller_review_summaries" to "authenticated";
grant references on table public."seller_review_summaries" to "authenticated";
grant trigger on table public."seller_review_summaries" to "authenticated";
grant maintain on table public."seller_review_summaries" to "authenticated";
grant insert on table public."seller_review_summaries" to "service_role";
grant select on table public."seller_review_summaries" to "service_role";
grant update on table public."seller_review_summaries" to "service_role";
grant delete on table public."seller_review_summaries" to "service_role";
grant truncate on table public."seller_review_summaries" to "service_role";
grant references on table public."seller_review_summaries" to "service_role";
grant maintain on table public."seller_review_summaries" to "service_role";
grant references on table public."seller_reviews" to "service_role";
grant maintain on table public."seller_reviews" to "service_role";
grant trigger on table public."seller_reviews" to "service_role";
grant select on table public."seller_reviews" to "service_role";
grant update on table public."seller_reviews" to "service_role";
grant delete on table public."seller_reviews" to "service_role";
grant truncate on table public."seller_reviews" to "service_role";
grant insert on table public."seller_reviews" to "service_role";
grant trigger on table public."seller_settlements" to "service_role";
grant references on table public."seller_settlements" to "service_role";
grant truncate on table public."seller_settlements" to "service_role";
grant delete on table public."seller_settlements" to "service_role";
grant update on table public."seller_settlements" to "service_role";
grant select on table public."seller_settlements" to "service_role";
grant insert on table public."seller_settlements" to "service_role";
grant maintain on table public."seller_settlements" to "service_role";
grant trigger on table public."seller_verifications" to "service_role";
grant references on table public."seller_verifications" to "service_role";
grant truncate on table public."seller_verifications" to "service_role";
grant delete on table public."seller_verifications" to "service_role";
grant update on table public."seller_verifications" to "service_role";
grant select on table public."seller_verifications" to "service_role";
grant insert on table public."seller_verifications" to "service_role";
grant maintain on table public."seller_verifications" to "service_role";
grant select on table public."service_areas" to "authenticated";
grant select on table public."service_areas" to "anon";
grant delete on table public."service_areas" to "service_role";
grant update on table public."service_areas" to "service_role";
grant select on table public."service_areas" to "service_role";
grant insert on table public."service_areas" to "service_role";
grant delete on table public."service_areas" to "authenticated";
grant update on table public."service_areas" to "authenticated";
grant insert on table public."service_areas" to "authenticated";
grant select on table public."stores" to "authenticated";
grant maintain on table public."stores" to "service_role";
grant trigger on table public."stores" to "service_role";
grant references on table public."stores" to "service_role";
grant truncate on table public."stores" to "service_role";
grant delete on table public."stores" to "service_role";
grant update on table public."stores" to "service_role";
grant select on table public."stores" to "service_role";
grant insert on table public."stores" to "service_role";
grant select on table public."stores" to "anon";
grant trigger on table public."user_blocks" to "service_role";
grant references on table public."user_blocks" to "service_role";
grant truncate on table public."user_blocks" to "service_role";
grant delete on table public."user_blocks" to "service_role";
grant update on table public."user_blocks" to "service_role";
grant select on table public."user_blocks" to "service_role";
grant insert on table public."user_blocks" to "service_role";
grant maintain on table public."user_blocks" to "authenticated";
grant trigger on table public."user_blocks" to "authenticated";
grant references on table public."user_blocks" to "authenticated";
grant truncate on table public."user_blocks" to "authenticated";
grant delete on table public."user_blocks" to "authenticated";
grant insert on table public."user_blocks" to "authenticated";
grant select on table public."user_blocks" to "authenticated";
grant update on table public."user_blocks" to "authenticated";
grant maintain on table public."user_blocks" to "service_role";
grant maintain on table public."user_consents" to "service_role";
grant trigger on table public."user_consents" to "service_role";
grant references on table public."user_consents" to "service_role";
grant truncate on table public."user_consents" to "service_role";
grant delete on table public."user_consents" to "service_role";
grant update on table public."user_consents" to "service_role";
grant select on table public."user_consents" to "service_role";
grant insert on table public."user_consents" to "service_role";
grant select on table public."user_consents" to "authenticated";
grant maintain on table public."user_reports" to "service_role";
grant insert on table public."user_reports" to "service_role";
grant select on table public."user_reports" to "service_role";
grant update on table public."user_reports" to "service_role";
grant select on table public."user_reports" to "authenticated";
grant delete on table public."user_reports" to "service_role";
grant truncate on table public."user_reports" to "service_role";
grant references on table public."user_reports" to "service_role";
grant trigger on table public."user_reports" to "service_role";

-- ============================================================
-- Grants: أعمدة
-- ============================================================

grant update ("status") on table public."bundle_orders" to "authenticated";
grant insert ("buyer_id") on table public."buyer_protection_claims" to "authenticated";
grant insert ("description") on table public."buyer_protection_claims" to "authenticated";
grant insert ("evidence_paths") on table public."buyer_protection_claims" to "authenticated";
grant insert ("order_id") on table public."buyer_protection_claims" to "authenticated";
grant insert ("reason") on table public."buyer_protection_claims" to "authenticated";
grant insert ("seller_id") on table public."buyer_protection_claims" to "authenticated";
grant insert ("product_id") on table public."cart_items" to "authenticated";
grant insert ("quantity") on table public."cart_items" to "authenticated";
grant update ("quantity") on table public."cart_items" to "authenticated";
grant insert ("user_id") on table public."cart_items" to "authenticated";
grant insert ("variant_id") on table public."cart_items" to "authenticated";
grant update ("read_at") on table public."messages" to "authenticated";
grant update ("is_read") on table public."notifications" to "authenticated";
grant update ("read_at") on table public."notifications" to "authenticated";
grant update ("processed_at") on table public."payment_webhook_events" to "service_role";
grant update ("processing_outcome") on table public."payment_webhook_events" to "service_role";
grant select ("amount_cents") on table public."payments" to "authenticated";
grant select ("created_at") on table public."payments" to "authenticated";
grant select ("currency") on table public."payments" to "authenticated";
grant select ("delivery_fee_cents") on table public."payments" to "authenticated";
grant select ("fee_cents") on table public."payments" to "authenticated";
grant select ("order_id") on table public."payments" to "authenticated";
grant select ("product_price_cents") on table public."payments" to "authenticated";
grant select ("status") on table public."payments" to "authenticated";
grant update ("processed_at") on table public."paymob_webhook_events" to "service_role";
grant update ("processing_outcome") on table public."paymob_webhook_events" to "service_role";
grant update ("status") on table public."product_offers" to "authenticated";
grant update ("status") on table public."product_orders" to "authenticated";
grant update ("audience") on table public."products" to "authenticated";
grant update ("category_id") on table public."products" to "authenticated";
grant update ("condition") on table public."products" to "authenticated";
grant insert ("condition") on table public."products" to "authenticated";
grant update ("created_at") on table public."products" to "authenticated";
grant update ("currency") on table public."products" to "authenticated";
grant update ("custom_category_name") on table public."products" to "authenticated";
grant update ("description") on table public."products" to "authenticated";
grant update ("has_variants") on table public."products" to "authenticated";
grant update ("id") on table public."products" to "authenticated";
grant insert ("location") on table public."products" to "authenticated";
grant update ("location") on table public."products" to "authenticated";
grant update ("owner_id") on table public."products" to "authenticated";
grant update ("price") on table public."products" to "authenticated";
grant insert ("quantity") on table public."products" to "authenticated";
grant update ("quantity") on table public."products" to "authenticated";
grant update ("search_custom_category_normalized") on table public."products" to "authenticated";
grant update ("search_description_normalized") on table public."products" to "authenticated";
grant update ("search_title_normalized") on table public."products" to "authenticated";
grant update ("service_area_id") on table public."products" to "service_role";
grant select ("service_area_id") on table public."products" to "service_role";
grant insert ("service_area_id") on table public."products" to "service_role";
grant select ("service_area_id") on table public."products" to "anon";
grant insert ("service_area_id") on table public."products" to "authenticated";
grant select ("service_area_id") on table public."products" to "authenticated";
grant update ("service_area_id") on table public."products" to "authenticated";
grant update ("status") on table public."products" to "authenticated";
grant update ("title") on table public."products" to "authenticated";
grant update ("avatar_url") on table public."profiles" to "authenticated";
grant insert ("avatar_url") on table public."profiles" to "authenticated";
grant insert ("display_name") on table public."profiles" to "authenticated";
grant update ("display_name") on table public."profiles" to "authenticated";
grant insert ("gender") on table public."profiles" to "authenticated";
grant update ("gender") on table public."profiles" to "authenticated";
grant update ("id") on table public."profiles" to "authenticated";
grant insert ("id") on table public."profiles" to "authenticated";
grant update ("discount_percent") on table public."seller_bundle_tiers" to "authenticated";
grant insert ("discount_percent") on table public."seller_bundle_tiers" to "authenticated";
grant update ("is_active") on table public."seller_bundle_tiers" to "authenticated";
grant insert ("is_active") on table public."seller_bundle_tiers" to "authenticated";
grant insert ("min_items") on table public."seller_bundle_tiers" to "authenticated";
grant update ("min_items") on table public."seller_bundle_tiers" to "authenticated";
grant insert ("seller_id") on table public."seller_bundle_tiers" to "authenticated";
grant insert ("buyer_id") on table public."seller_reviews" to "authenticated";
grant select ("comment") on table public."seller_reviews" to "anon";
grant insert ("comment") on table public."seller_reviews" to "authenticated";
grant select ("comment") on table public."seller_reviews" to "authenticated";
grant select ("created_at") on table public."seller_reviews" to "authenticated";
grant select ("created_at") on table public."seller_reviews" to "anon";
grant select ("id") on table public."seller_reviews" to "anon";
grant select ("id") on table public."seller_reviews" to "authenticated";
grant insert ("order_id") on table public."seller_reviews" to "authenticated";
grant select ("rating") on table public."seller_reviews" to "authenticated";
grant select ("rating") on table public."seller_reviews" to "anon";
grant insert ("rating") on table public."seller_reviews" to "authenticated";
grant select ("seller_id") on table public."seller_reviews" to "authenticated";
grant select ("seller_id") on table public."seller_reviews" to "anon";
grant insert ("seller_id") on table public."seller_reviews" to "authenticated";
grant select ("status") on table public."seller_reviews" to "anon";
grant select ("status") on table public."seller_reviews" to "authenticated";
grant update ("status") on table public."seller_reviews" to "authenticated";
grant select ("id") on table public."seller_verifications" to "authenticated";
grant update ("reviewed_at") on table public."seller_verifications" to "authenticated";
grant select ("reviewed_at") on table public."seller_verifications" to "anon";
grant select ("reviewed_at") on table public."seller_verifications" to "authenticated";
grant update ("reviewed_by") on table public."seller_verifications" to "authenticated";
grant select ("seller_id") on table public."seller_verifications" to "authenticated";
grant select ("seller_id") on table public."seller_verifications" to "anon";
grant insert ("seller_id") on table public."seller_verifications" to "authenticated";
grant select ("status") on table public."seller_verifications" to "authenticated";
grant select ("status") on table public."seller_verifications" to "anon";
grant update ("status") on table public."seller_verifications" to "authenticated";
grant select ("submitted_at") on table public."seller_verifications" to "authenticated";
grant select ("updated_at") on table public."seller_verifications" to "authenticated";
grant update ("updated_at") on table public."seller_verifications" to "authenticated";
grant select ("verification_type") on table public."seller_verifications" to "authenticated";
grant insert ("verification_type") on table public."seller_verifications" to "authenticated";
grant select ("verification_type") on table public."seller_verifications" to "anon";
grant select ("activity_area") on table public."stores" to "authenticated";
grant update ("activity_area") on table public."stores" to "authenticated";
grant select ("activity_area") on table public."stores" to "anon";
grant update ("banner_url") on table public."stores" to "authenticated";
grant update ("description") on table public."stores" to "authenticated";
grant update ("facebook_url") on table public."stores" to "authenticated";
grant update ("instagram_url") on table public."stores" to "authenticated";
grant update ("logo_url") on table public."stores" to "authenticated";
grant update ("slug") on table public."stores" to "authenticated";
grant select ("slug") on table public."stores" to "anon";
grant select ("slug") on table public."stores" to "authenticated";
grant update ("store_name") on table public."stores" to "authenticated";

-- ============================================================
-- Grants: دوال (سحب execute الافتراضي من public الأول لكل دالة لها ACL صريح)
-- ============================================================

revoke all on function public."accept_product_offer"(p_offer_id uuid) from public;
grant execute on function public."accept_product_offer"(p_offer_id uuid) to "service_role";
revoke all on function public."accept_product_offer_with_delivery"(p_offer_id uuid, p_actor_id uuid, p_verified_road_distance_km numeric) from public;
grant execute on function public."accept_product_offer_with_delivery"(p_offer_id uuid, p_actor_id uuid, p_verified_road_distance_km numeric) to "service_role";
revoke all on function public."accept_protected_product_order"(p_order_id uuid, p_policy_version text DEFAULT 'buyer-protection-v1'::text) from public;
grant execute on function public."accept_protected_product_order"(p_order_id uuid, p_policy_version text DEFAULT 'buyer-protection-v1'::text) to "service_role";
grant execute on function public."accept_protected_product_order"(p_order_id uuid, p_policy_version text DEFAULT 'buyer-protection-v1'::text) to "authenticated";
revoke all on function public."admin_auction_stats"() from public;
grant execute on function public."admin_auction_stats"() to "authenticated";
grant execute on function public."admin_auction_stats"() to "service_role";
revoke all on function public."admin_clear_order_review"(p_order_id uuid, p_note text DEFAULT NULL::text) from public;
grant execute on function public."admin_clear_order_review"(p_order_id uuid, p_note text DEFAULT NULL::text) to "authenticated";
grant execute on function public."admin_clear_order_review"(p_order_id uuid, p_note text DEFAULT NULL::text) to "service_role";
revoke all on function public."admin_dashboard_overview"() from public;
grant execute on function public."admin_dashboard_overview"() to "service_role";
grant execute on function public."admin_dashboard_overview"() to "authenticated";
revoke all on function public."admin_list_auction_audit"(p_auction_id uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 100) from public;
grant execute on function public."admin_list_auction_audit"(p_auction_id uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 100) to "service_role";
grant execute on function public."admin_list_auction_audit"(p_auction_id uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 100) to "authenticated";
revoke all on function public."admin_list_claims"(p_limit integer DEFAULT 50) from public;
grant execute on function public."admin_list_claims"(p_limit integer DEFAULT 50) to "service_role";
grant execute on function public."admin_list_claims"(p_limit integer DEFAULT 50) to "authenticated";
revoke all on function public."admin_list_deletion_requests"(p_limit integer DEFAULT 50) from public;
grant execute on function public."admin_list_deletion_requests"(p_limit integer DEFAULT 50) to "authenticated";
grant execute on function public."admin_list_deletion_requests"(p_limit integer DEFAULT 50) to "service_role";
revoke all on function public."admin_list_orders"(p_only_review boolean DEFAULT false, p_limit integer DEFAULT 50) from public;
grant execute on function public."admin_list_orders"(p_only_review boolean DEFAULT false, p_limit integer DEFAULT 50) to "service_role";
grant execute on function public."admin_list_orders"(p_only_review boolean DEFAULT false, p_limit integer DEFAULT 50) to "authenticated";
revoke all on function public."admin_list_pending_auctions"(p_limit integer DEFAULT 100) from public;
grant execute on function public."admin_list_pending_auctions"(p_limit integer DEFAULT 100) to "service_role";
grant execute on function public."admin_list_pending_auctions"(p_limit integer DEFAULT 100) to "authenticated";
revoke all on function public."admin_list_products"(p_search text DEFAULT NULL::text, p_limit integer DEFAULT 50) from public;
grant execute on function public."admin_list_products"(p_search text DEFAULT NULL::text, p_limit integer DEFAULT 50) to "service_role";
grant execute on function public."admin_list_products"(p_search text DEFAULT NULL::text, p_limit integer DEFAULT 50) to "authenticated";
revoke all on function public."admin_list_reports"(p_limit integer DEFAULT 50) from public;
grant execute on function public."admin_list_reports"(p_limit integer DEFAULT 50) to "authenticated";
grant execute on function public."admin_list_reports"(p_limit integer DEFAULT 50) to "service_role";
revoke all on function public."admin_list_users"(p_search text DEFAULT NULL::text, p_limit integer DEFAULT 50) from public;
grant execute on function public."admin_list_users"(p_search text DEFAULT NULL::text, p_limit integer DEFAULT 50) to "authenticated";
grant execute on function public."admin_list_users"(p_search text DEFAULT NULL::text, p_limit integer DEFAULT 50) to "service_role";
revoke all on function public."admin_review_auction"(p_auction_id uuid, p_approve boolean, p_note text DEFAULT NULL::text) from public;
grant execute on function public."admin_review_auction"(p_auction_id uuid, p_approve boolean, p_note text DEFAULT NULL::text) to "service_role";
grant execute on function public."admin_review_auction"(p_auction_id uuid, p_approve boolean, p_note text DEFAULT NULL::text) to "authenticated";
revoke all on function public."admin_review_report"(p_report_id uuid, p_status text, p_note text DEFAULT NULL::text) from public;
grant execute on function public."admin_review_report"(p_report_id uuid, p_status text, p_note text DEFAULT NULL::text) to "authenticated";
grant execute on function public."admin_review_report"(p_report_id uuid, p_status text, p_note text DEFAULT NULL::text) to "service_role";
revoke all on function public."admin_set_product_status"(p_product_id uuid, p_status text, p_reason text DEFAULT NULL::text) from public;
grant execute on function public."admin_set_product_status"(p_product_id uuid, p_status text, p_reason text DEFAULT NULL::text) to "authenticated";
grant execute on function public."admin_set_product_status"(p_product_id uuid, p_status text, p_reason text DEFAULT NULL::text) to "service_role";
revoke all on function public."admin_set_user_suspension"(p_user_id uuid, p_suspend boolean, p_reason text DEFAULT NULL::text) from public;
grant execute on function public."admin_set_user_suspension"(p_user_id uuid, p_suspend boolean, p_reason text DEFAULT NULL::text) to "authenticated";
grant execute on function public."admin_set_user_suspension"(p_user_id uuid, p_suspend boolean, p_reason text DEFAULT NULL::text) to "service_role";
revoke all on function public."apply_checkout_order_lifecycle"() from public;
grant execute on function public."apply_checkout_order_lifecycle"() to "service_role";
revoke all on function public."apply_gender_change_request"() from public;
grant execute on function public."apply_gender_change_request"() to "service_role";
revoke all on function public."assign_default_buyer_role"() from public;
grant execute on function public."assign_default_buyer_role"() to "service_role";
revoke all on function public."auction_audit_trigger"() from public;
grant execute on function public."auction_audit_trigger"() to "service_role";
revoke all on function public."auction_bid_increment"(p_price numeric, p_custom numeric DEFAULT NULL::numeric) from public;
grant execute on function public."auction_bid_increment"(p_price numeric, p_custom numeric DEFAULT NULL::numeric) to "service_role";
revoke all on function public."auction_notify"(p_user_id uuid, p_type text, p_title text, p_body text, p_auction product_auctions, p_event_suffix text) from public;
grant execute on function public."auction_notify"(p_user_id uuid, p_type text, p_title text, p_body text, p_auction product_auctions, p_event_suffix text) to "service_role";
revoke all on function public."auction_product_lock"(p_product_id uuid) from public;
grant execute on function public."auction_product_lock"(p_product_id uuid) to "service_role";
revoke all on function public."auction_public_json"(a product_auctions) from public;
grant execute on function public."auction_public_json"(a product_auctions) to "service_role";
revoke all on function public."auction_settings_audit_trigger"() from public;
grant execute on function public."auction_settings_audit_trigger"() to "service_role";
revoke all on function public."auction_viewer_allowed"(p_product_id uuid) from public;
grant execute on function public."auction_viewer_allowed"(p_product_id uuid) to "service_role";
revoke all on function public."buy_now_auction"(p_auction_id uuid) from public;
grant execute on function public."buy_now_auction"(p_auction_id uuid) to "authenticated";
grant execute on function public."buy_now_auction"(p_auction_id uuid) to "service_role";
revoke all on function public."cancel_accepted_bundle_order"(p_bundle_order_id uuid, p_reason text, p_note text DEFAULT NULL::text) from public;
grant execute on function public."cancel_accepted_bundle_order"(p_bundle_order_id uuid, p_reason text, p_note text DEFAULT NULL::text) to "authenticated";
grant execute on function public."cancel_accepted_bundle_order"(p_bundle_order_id uuid, p_reason text, p_note text DEFAULT NULL::text) to "service_role";
revoke all on function public."cancel_accepted_order"(p_order_id uuid, p_reason text, p_note text DEFAULT NULL::text) from public;
grant execute on function public."cancel_accepted_order"(p_order_id uuid, p_reason text, p_note text DEFAULT NULL::text) to "authenticated";
grant execute on function public."cancel_accepted_order"(p_order_id uuid, p_reason text, p_note text DEFAULT NULL::text) to "service_role";
revoke all on function public."cancel_product_auction"(p_auction_id uuid) from public;
grant execute on function public."cancel_product_auction"(p_auction_id uuid) to "service_role";
grant execute on function public."cancel_product_auction"(p_auction_id uuid) to "authenticated";
revoke all on function public."claim_push_notification_delivery"(p_notification_id uuid, p_device_token_id uuid) from public;
grant execute on function public."claim_push_notification_delivery"(p_notification_id uuid, p_device_token_id uuid) to "service_role";
revoke all on function public."clear_product_pickup_point"(p_product_id uuid) from public;
grant execute on function public."clear_product_pickup_point"(p_product_id uuid) to "authenticated";
grant execute on function public."clear_product_pickup_point"(p_product_id uuid) to "service_role";
revoke all on function public."complete_first_login_consent"(p_date_of_birth date, p_policy_version text, p_app_version text, p_marketing_consent boolean DEFAULT false) from public;
grant execute on function public."complete_first_login_consent"(p_date_of_birth date, p_policy_version text, p_app_version text, p_marketing_consent boolean DEFAULT false) to "service_role";
grant execute on function public."complete_first_login_consent"(p_date_of_birth date, p_policy_version text, p_app_version text, p_marketing_consent boolean DEFAULT false) to "authenticated";
revoke all on function public."confirm_cash_on_delivery_collection"(p_order_id uuid, p_collected boolean, p_collection_reference text DEFAULT NULL::text) from public;
grant execute on function public."confirm_cash_on_delivery_collection"(p_order_id uuid, p_collected boolean, p_collection_reference text DEFAULT NULL::text) to "service_role";
revoke all on function public."consume_ai_usage_attempt"(p_service_key text, p_request_id uuid, p_attempt_no integer, p_model text) from public;
grant execute on function public."consume_ai_usage_attempt"(p_service_key text, p_request_id uuid, p_attempt_no integer, p_model text) to "authenticated";
grant execute on function public."consume_ai_usage_attempt"(p_service_key text, p_request_id uuid, p_attempt_no integer, p_model text) to "service_role";
revoke all on function public."consume_ai_usage_attempt_for_user"(p_user_id uuid, p_service_key text, p_request_id uuid, p_attempt_no integer, p_model text) from public;
grant execute on function public."consume_ai_usage_attempt_for_user"(p_user_id uuid, p_service_key text, p_request_id uuid, p_attempt_no integer, p_model text) to "service_role";
revoke all on function public."counter_product_offer"(p_offer_id uuid, p_counter_price numeric, p_counter_message text DEFAULT NULL::text) from public;
grant execute on function public."counter_product_offer"(p_offer_id uuid, p_counter_price numeric, p_counter_message text DEFAULT NULL::text) to "authenticated";
grant execute on function public."counter_product_offer"(p_offer_id uuid, p_counter_price numeric, p_counter_message text DEFAULT NULL::text) to "service_role";
revoke all on function public."create_auction_order"(a product_auctions) from public;
grant execute on function public."create_auction_order"(a product_auctions) to "service_role";
revoke all on function public."create_delivery_bundle_order"(p_buyer_id uuid, p_seller_id uuid, p_items jsonb, p_delivery_service_area_id uuid, p_delivery_address text, p_delivery_latitude double precision, p_delivery_longitude double precision, p_delivery_road_distance_km numeric, p_delivery_landmark text DEFAULT NULL::text) from public;
grant execute on function public."create_delivery_bundle_order"(p_buyer_id uuid, p_seller_id uuid, p_items jsonb, p_delivery_service_area_id uuid, p_delivery_address text, p_delivery_latitude double precision, p_delivery_longitude double precision, p_delivery_road_distance_km numeric, p_delivery_landmark text DEFAULT NULL::text) to "service_role";
grant execute on function public."create_delivery_bundle_order"(p_buyer_id uuid, p_seller_id uuid, p_items jsonb, p_delivery_service_area_id uuid, p_delivery_address text, p_delivery_latitude double precision, p_delivery_longitude double precision, p_delivery_road_distance_km numeric, p_delivery_landmark text DEFAULT NULL::text) to "authenticated";
revoke all on function public."create_delivery_product_order"(p_buyer_id uuid, p_product_id uuid, p_variant_id uuid, p_quantity integer, p_service_area_id uuid, p_delivery_address text, p_delivery_landmark text, p_delivery_latitude double precision, p_delivery_longitude double precision, p_delivery_road_distance_km numeric) from public;
grant execute on function public."create_delivery_product_order"(p_buyer_id uuid, p_product_id uuid, p_variant_id uuid, p_quantity integer, p_service_area_id uuid, p_delivery_address text, p_delivery_landmark text, p_delivery_latitude double precision, p_delivery_longitude double precision, p_delivery_road_distance_km numeric) to "service_role";
revoke all on function public."create_delivery_product_order_checkout"(p_buyer_id uuid, p_product_id uuid, p_variant_id uuid, p_quantity integer, p_service_area_id uuid, p_delivery_address text, p_delivery_landmark text, p_delivery_latitude double precision, p_delivery_longitude double precision, p_delivery_road_distance_km numeric, p_buyer_protection_selected boolean, p_checkout_payment_method text) from public;
grant execute on function public."create_delivery_product_order_checkout"(p_buyer_id uuid, p_product_id uuid, p_variant_id uuid, p_quantity integer, p_service_area_id uuid, p_delivery_address text, p_delivery_landmark text, p_delivery_latitude double precision, p_delivery_longitude double precision, p_delivery_road_distance_km numeric, p_buyer_protection_selected boolean, p_checkout_payment_method text) to "service_role";
revoke all on function public."create_personal_pickup_product_order"(p_product_id uuid, p_variant_id uuid DEFAULT NULL::uuid, p_quantity integer DEFAULT 1) from public;
grant execute on function public."create_personal_pickup_product_order"(p_product_id uuid, p_variant_id uuid DEFAULT NULL::uuid, p_quantity integer DEFAULT 1) to "service_role";
grant execute on function public."create_personal_pickup_product_order"(p_product_id uuid, p_variant_id uuid DEFAULT NULL::uuid, p_quantity integer DEFAULT 1) to "authenticated";
revoke all on function public."create_product_auction"(p_product_id uuid, p_starting_price numeric, p_reserve_price numeric DEFAULT NULL::numeric, p_buy_now_price numeric DEFAULT NULL::numeric, p_duration_days integer DEFAULT 3, p_bid_increment numeric DEFAULT NULL::numeric) from public;
grant execute on function public."create_product_auction"(p_product_id uuid, p_starting_price numeric, p_reserve_price numeric DEFAULT NULL::numeric, p_buy_now_price numeric DEFAULT NULL::numeric, p_duration_days integer DEFAULT 3, p_bid_increment numeric DEFAULT NULL::numeric) to "authenticated";
grant execute on function public."create_product_auction"(p_product_id uuid, p_starting_price numeric, p_reserve_price numeric DEFAULT NULL::numeric, p_buy_now_price numeric DEFAULT NULL::numeric, p_duration_days integer DEFAULT 3, p_bid_increment numeric DEFAULT NULL::numeric) to "service_role";
revoke all on function public."create_seller_settlement_on_receipt"() from public;
grant execute on function public."create_seller_settlement_on_receipt"() to "service_role";
revoke all on function public."create_user_notification"(p_user_id uuid, p_type text, p_title text, p_body text, p_data jsonb, p_event_key text) from public;
grant execute on function public."create_user_notification"(p_user_id uuid, p_type text, p_title text, p_body text, p_data jsonb, p_event_key text) to "service_role";
revoke all on function public."deactivate_device_token"(p_token text) from public;
grant execute on function public."deactivate_device_token"(p_token text) to "authenticated";
grant execute on function public."deactivate_device_token"(p_token text) to "service_role";
revoke all on function public."dispatch_kenza_push_notification"() from public;
grant execute on function public."dispatch_kenza_push_notification"() to "service_role";
revoke all on function public."enforce_checkout_fulfillment_payment"() from public;
grant execute on function public."enforce_checkout_fulfillment_payment"() to "service_role";
revoke all on function public."enforce_daily_offer_limit"() from public;
grant execute on function public."enforce_daily_offer_limit"() to "service_role";
revoke all on function public."enforce_message_block"() from public;
grant execute on function public."enforce_message_block"() to "service_role";
revoke all on function public."enforce_seller_bundle_tier_limit"() from public;
grant execute on function public."enforce_seller_bundle_tier_limit"() to "service_role";
revoke all on function public."finalize_auction"(p_auction_id uuid) from public;
grant execute on function public."finalize_auction"(p_auction_id uuid) to "service_role";
revoke all on function public."finalize_auction_row"(a product_auctions) from public;
grant execute on function public."finalize_auction_row"(a product_auctions) to "service_role";
revoke all on function public."finish_ai_usage_attempt"(p_service_key text, p_request_id uuid, p_attempt_no integer, p_http_status integer, p_succeeded boolean, p_input_tokens bigint DEFAULT NULL::bigint, p_output_tokens bigint DEFAULT NULL::bigint) from public;
grant execute on function public."finish_ai_usage_attempt"(p_service_key text, p_request_id uuid, p_attempt_no integer, p_http_status integer, p_succeeded boolean, p_input_tokens bigint DEFAULT NULL::bigint, p_output_tokens bigint DEFAULT NULL::bigint) to "authenticated";
grant execute on function public."finish_ai_usage_attempt"(p_service_key text, p_request_id uuid, p_attempt_no integer, p_http_status integer, p_succeeded boolean, p_input_tokens bigint DEFAULT NULL::bigint, p_output_tokens bigint DEFAULT NULL::bigint) to "service_role";
revoke all on function public."finish_ai_usage_attempt_for_user"(p_user_id uuid, p_service_key text, p_request_id uuid, p_attempt_no integer, p_http_status integer, p_succeeded boolean, p_input_tokens bigint DEFAULT NULL::bigint, p_output_tokens bigint DEFAULT NULL::bigint) from public;
grant execute on function public."finish_ai_usage_attempt_for_user"(p_user_id uuid, p_service_key text, p_request_id uuid, p_attempt_no integer, p_http_status integer, p_succeeded boolean, p_input_tokens bigint DEFAULT NULL::bigint, p_output_tokens bigint DEFAULT NULL::bigint) to "service_role";
revoke all on function public."finish_push_notification_delivery"(p_notification_id uuid, p_device_token_id uuid, p_success boolean, p_error text DEFAULT NULL::text) from public;
grant execute on function public."finish_push_notification_delivery"(p_notification_id uuid, p_device_token_id uuid, p_success boolean, p_error text DEFAULT NULL::text) to "service_role";
revoke all on function public."freeze_my_account"() from public;
grant execute on function public."freeze_my_account"() to "authenticated";
grant execute on function public."freeze_my_account"() to "service_role";
revoke all on function public."get_auction_bids"(p_auction_id uuid, p_limit integer DEFAULT 50) from public;
grant execute on function public."get_auction_bids"(p_auction_id uuid, p_limit integer DEFAULT 50) to "authenticated";
grant execute on function public."get_auction_bids"(p_auction_id uuid, p_limit integer DEFAULT 50) to "anon";
grant execute on function public."get_auction_bids"(p_auction_id uuid, p_limit integer DEFAULT 50) to "service_role";
revoke all on function public."get_delivery_route_input"(p_product_id uuid) from public;
grant execute on function public."get_delivery_route_input"(p_product_id uuid) to "service_role";
revoke all on function public."get_favorite_count"(p_product_id uuid) from public;
grant execute on function public."get_favorite_count"(p_product_id uuid) to "anon";
grant execute on function public."get_favorite_count"(p_product_id uuid) to "authenticated";
grant execute on function public."get_favorite_count"(p_product_id uuid) to "service_role";
revoke all on function public."get_favorite_counts"(p_product_ids uuid[]) from public;
grant execute on function public."get_favorite_counts"(p_product_ids uuid[]) to "anon";
grant execute on function public."get_favorite_counts"(p_product_ids uuid[]) to "authenticated";
grant execute on function public."get_favorite_counts"(p_product_ids uuid[]) to "service_role";
revoke all on function public."get_my_auctions"(p_section text DEFAULT 'all'::text, p_limit integer DEFAULT 50) from public;
grant execute on function public."get_my_auctions"(p_section text DEFAULT 'all'::text, p_limit integer DEFAULT 50) to "authenticated";
grant execute on function public."get_my_auctions"(p_section text DEFAULT 'all'::text, p_limit integer DEFAULT 50) to "service_role";
revoke all on function public."get_product_auction"(p_product_id uuid) from public;
grant execute on function public."get_product_auction"(p_product_id uuid) to "authenticated";
grant execute on function public."get_product_auction"(p_product_id uuid) to "anon";
grant execute on function public."get_product_auction"(p_product_id uuid) to "service_role";
revoke all on function public."get_product_pickup_point"(p_product_id uuid) from public;
grant execute on function public."get_product_pickup_point"(p_product_id uuid) to "service_role";
grant execute on function public."get_product_pickup_point"(p_product_id uuid) to "authenticated";
revoke all on function public."get_seller_auction_stats"() from public;
grant execute on function public."get_seller_auction_stats"() to "service_role";
grant execute on function public."get_seller_auction_stats"() to "authenticated";
revoke all on function public."get_seller_follower_count"(p_seller_id uuid) from public;
grant execute on function public."get_seller_follower_count"(p_seller_id uuid) to "service_role";
grant execute on function public."get_seller_follower_count"(p_seller_id uuid) to "anon";
grant execute on function public."get_seller_follower_count"(p_seller_id uuid) to "authenticated";
revoke all on function public."get_seller_sold_count"(p_seller_id uuid) from public;
grant execute on function public."get_seller_sold_count"(p_seller_id uuid) to "anon";
grant execute on function public."get_seller_sold_count"(p_seller_id uuid) to "service_role";
grant execute on function public."get_seller_sold_count"(p_seller_id uuid) to "authenticated";
revoke all on function public."get_service_area_route_input"(p_service_area_id uuid) from public;
grant execute on function public."get_service_area_route_input"(p_service_area_id uuid) to "service_role";
revoke all on function public."grant_kenza_admin"(p_user_id uuid) from public;
grant execute on function public."grant_kenza_admin"(p_user_id uuid) to "service_role";
grant execute on function public."grant_kenza_admin"(p_user_id uuid) to "authenticated";
revoke all on function public."grant_marketing_consent"(p_policy_version text, p_app_version text) from public;
grant execute on function public."grant_marketing_consent"(p_policy_version text, p_app_version text) to "service_role";
grant execute on function public."grant_marketing_consent"(p_policy_version text, p_app_version text) to "authenticated";
revoke all on function public."guard_auction_listing_bundle_item_insert"() from public;
grant execute on function public."guard_auction_listing_bundle_item_insert"() to "service_role";
revoke all on function public."guard_auction_listing_image_change"() from public;
grant execute on function public."guard_auction_listing_image_change"() to "service_role";
revoke all on function public."guard_auction_listing_offer_insert"() from public;
grant execute on function public."guard_auction_listing_offer_insert"() to "service_role";
revoke all on function public."guard_auction_listing_product_delete"() from public;
grant execute on function public."guard_auction_listing_product_delete"() to "service_role";
revoke all on function public."guard_auction_listing_product_update"() from public;
grant execute on function public."guard_auction_listing_product_update"() to "service_role";
revoke all on function public."guard_auction_listing_variant_change"() from public;
grant execute on function public."guard_auction_listing_variant_change"() to "service_role";
revoke all on function public."guard_auction_single_item"() from public;
grant execute on function public."guard_auction_single_item"() to "service_role";
grant execute on function public."guard_auction_single_item"() to "authenticated";
grant execute on function public."guard_auction_single_item"() to "anon";
revoke all on function public."guard_bundle_reserved_variant_quantity"() from public;
grant execute on function public."guard_bundle_reserved_variant_quantity"() to "service_role";
revoke all on function public."guard_pickup_address_snapshot"() from public;
grant execute on function public."guard_pickup_address_snapshot"() to "service_role";
revoke all on function public."guard_product_publication_with_moderation"() from public;
grant execute on function public."guard_product_publication_with_moderation"() to "service_role";
revoke all on function public."guard_product_variant_mode"() from public;
grant execute on function public."guard_product_variant_mode"() to "service_role";
grant execute on function public."guard_product_variant_mode"() to "authenticated";
revoke all on function public."guard_profile_gender_change"() from public;
grant execute on function public."guard_profile_gender_change"() to "service_role";
grant execute on function public."guard_profile_gender_change"() to "authenticated";
revoke all on function public."guard_reserved_product_metadata"() from public;
grant execute on function public."guard_reserved_product_metadata"() to "authenticated";
grant execute on function public."guard_reserved_product_metadata"() to "service_role";
revoke all on function public."handle_new_user"() from public;
grant execute on function public."handle_new_user"() to "supabase_auth_admin";
grant execute on function public."handle_new_user"() to "service_role";
revoke all on function public."hold_settlement_for_protection_claim"() from public;
grant execute on function public."hold_settlement_for_protection_claim"() to "service_role";
revoke all on function public."increment_product_view"(p_product_id uuid) from public;
grant execute on function public."increment_product_view"(p_product_id uuid) to "anon";
grant execute on function public."increment_product_view"(p_product_id uuid) to "authenticated";
grant execute on function public."increment_product_view"(p_product_id uuid) to "service_role";
revoke all on function public."is_active_member_profile"(p_user_id uuid) from public;
grant execute on function public."is_active_member_profile"(p_user_id uuid) to "service_role";
grant execute on function public."is_active_member_profile"(p_user_id uuid) to "authenticated";
grant execute on function public."is_active_member_profile"(p_user_id uuid) to "anon";
revoke all on function public."is_kenza_admin"() from public;
grant execute on function public."is_kenza_admin"() to "authenticated";
grant execute on function public."is_kenza_admin"() to "service_role";
grant execute on function public."is_kenza_admin"() to "anon";
revoke all on function public."is_kenza_super_admin"() from public;
grant execute on function public."is_kenza_super_admin"() to "service_role";
grant execute on function public."is_kenza_super_admin"() to "authenticated";
revoke all on function public."kenza_assign_store_slug"() from public;
grant execute on function public."kenza_assign_store_slug"() to "anon";
grant execute on function public."kenza_assign_store_slug"() to "service_role";
grant execute on function public."kenza_assign_store_slug"() to "authenticated";
revoke all on function public."kenza_slugify"(p_name text) from public;
grant execute on function public."kenza_slugify"(p_name text) to "authenticated";
grant execute on function public."kenza_slugify"(p_name text) to "anon";
grant execute on function public."kenza_slugify"(p_name text) to "service_role";
revoke all on function public."list_active_auctions"(p_search text DEFAULT NULL::text, p_category_ids uuid[] DEFAULT NULL::uuid[], p_ending_soon boolean DEFAULT false, p_limit integer DEFAULT 50) from public;
grant execute on function public."list_active_auctions"(p_search text DEFAULT NULL::text, p_category_ids uuid[] DEFAULT NULL::uuid[], p_ending_soon boolean DEFAULT false, p_limit integer DEFAULT 50) to "service_role";
grant execute on function public."list_active_auctions"(p_search text DEFAULT NULL::text, p_category_ids uuid[] DEFAULT NULL::uuid[], p_ending_soon boolean DEFAULT false, p_limit integer DEFAULT 50) to "authenticated";
grant execute on function public."list_active_auctions"(p_search text DEFAULT NULL::text, p_category_ids uuid[] DEFAULT NULL::uuid[], p_ending_soon boolean DEFAULT false, p_limit integer DEFAULT 50) to "anon";
revoke all on function public."log_admin_action"(p_action text, p_target_type text, p_target_id text, p_reason text) from public;
grant execute on function public."log_admin_action"(p_action text, p_target_type text, p_target_id text, p_reason text) to "service_role";
revoke all on function public."log_admin_user_data_access"(p_subject_user_id uuid, p_action text, p_reason text) from public;
grant execute on function public."log_admin_user_data_access"(p_subject_user_id uuid, p_action text, p_reason text) to "service_role";
grant execute on function public."log_admin_user_data_access"(p_subject_user_id uuid, p_action text, p_reason text) to "authenticated";
revoke all on function public."nearest_product_ids"(p_latitude double precision, p_longitude double precision, p_limit integer DEFAULT 20, p_offset integer DEFAULT 0) from public;
grant execute on function public."nearest_product_ids"(p_latitude double precision, p_longitude double precision, p_limit integer DEFAULT 20, p_offset integer DEFAULT 0) to "anon";
grant execute on function public."nearest_product_ids"(p_latitude double precision, p_longitude double precision, p_limit integer DEFAULT 20, p_offset integer DEFAULT 0) to "service_role";
grant execute on function public."nearest_product_ids"(p_latitude double precision, p_longitude double precision, p_limit integer DEFAULT 20, p_offset integer DEFAULT 0) to "authenticated";
revoke all on function public."normalize_search_text"(p_text text) from public;
grant execute on function public."normalize_search_text"(p_text text) to "service_role";
grant execute on function public."normalize_search_text"(p_text text) to "authenticated";
grant execute on function public."normalize_search_text"(p_text text) to "anon";
revoke all on function public."notify_followers_new_product"() from public;
grant execute on function public."notify_followers_new_product"() to "service_role";
revoke all on function public."notify_new_message"() from public;
grant execute on function public."notify_new_message"() to "service_role";
revoke all on function public."notify_offer_activity"() from public;
grant execute on function public."notify_offer_activity"() to "service_role";
revoke all on function public."notify_order_activity"() from public;
grant execute on function public."notify_order_activity"() to "service_role";
revoke all on function public."notify_product_review_outcome"() from public;
grant execute on function public."notify_product_review_outcome"() to "service_role";
revoke all on function public."place_auction_bid"(p_auction_id uuid, p_max_amount numeric) from public;
grant execute on function public."place_auction_bid"(p_auction_id uuid, p_max_amount numeric) to "authenticated";
grant execute on function public."place_auction_bid"(p_auction_id uuid, p_max_amount numeric) to "service_role";
revoke all on function public."prevent_bundle_item_changes"() from public;
grant execute on function public."prevent_bundle_item_changes"() to "service_role";
revoke all on function public."prevent_payment_webhook_event_raw_change"() from public;
grant execute on function public."prevent_payment_webhook_event_raw_change"() to "service_role";
revoke all on function public."prevent_paymob_webhook_event_raw_change"() from public;
grant execute on function public."prevent_paymob_webhook_event_raw_change"() to "service_role";
revoke all on function public."process_auction_reminders"() from public;
grant execute on function public."process_auction_reminders"() to "service_role";
revoke all on function public."process_ended_auctions"() from public;
grant execute on function public."process_ended_auctions"() to "service_role";
revoke all on function public."process_expired_buyer_protection_windows"() from public;
grant execute on function public."process_expired_buyer_protection_windows"() to "service_role";
revoke all on function public."process_pending_bundle_orders"() from public;
grant execute on function public."process_pending_bundle_orders"() to "service_role";
revoke all on function public."process_pending_product_orders"() from public;
grant execute on function public."process_pending_product_orders"() to "service_role";
revoke all on function public."redeem_seller_invite"(p_token_hash text) from public;
grant execute on function public."redeem_seller_invite"(p_token_hash text) to "service_role";
grant execute on function public."redeem_seller_invite"(p_token_hash text) to "authenticated";
revoke all on function public."register_device_token"(p_token text, p_platform text DEFAULT 'android'::text) from public;
grant execute on function public."register_device_token"(p_token text, p_platform text DEFAULT 'android'::text) to "service_role";
grant execute on function public."register_device_token"(p_token text, p_platform text DEFAULT 'android'::text) to "authenticated";
revoke all on function public."request_account_deletion"() from public;
grant execute on function public."request_account_deletion"() to "authenticated";
grant execute on function public."request_account_deletion"() to "service_role";
revoke all on function public."request_bundle_order_postponement"(p_bundle_order_id uuid, p_requested_until timestamp with time zone) from public;
grant execute on function public."request_bundle_order_postponement"(p_bundle_order_id uuid, p_requested_until timestamp with time zone) to "service_role";
grant execute on function public."request_bundle_order_postponement"(p_bundle_order_id uuid, p_requested_until timestamp with time zone) to "authenticated";
revoke all on function public."request_order_postponement"(p_order_id uuid, p_requested_until timestamp with time zone) from public;
grant execute on function public."request_order_postponement"(p_order_id uuid, p_requested_until timestamp with time zone) to "service_role";
grant execute on function public."request_order_postponement"(p_order_id uuid, p_requested_until timestamp with time zone) to "authenticated";
revoke all on function public."require_kenza_admin"() from public;
grant execute on function public."require_kenza_admin"() to "service_role";
revoke all on function public."require_verified_bundle_delivery_snapshot"() from public;
grant execute on function public."require_verified_bundle_delivery_snapshot"() to "service_role";
revoke all on function public."require_verified_delivery_snapshot"() from public;
grant execute on function public."require_verified_delivery_snapshot"() to "service_role";
grant execute on function public."require_verified_delivery_snapshot"() to "authenticated";
revoke all on function public."reset_product_moderation_after_image_change"() from public;
grant execute on function public."reset_product_moderation_after_image_change"() to "service_role";
revoke all on function public."resolve_buyer_protection_claim"(p_claim_id uuid, p_upheld boolean, p_return_shipping_fee_cents bigint DEFAULT 0, p_resolution_note text DEFAULT NULL::text) from public;
grant execute on function public."resolve_buyer_protection_claim"(p_claim_id uuid, p_upheld boolean, p_return_shipping_fee_cents bigint DEFAULT 0, p_resolution_note text DEFAULT NULL::text) to "authenticated";
grant execute on function public."resolve_buyer_protection_claim"(p_claim_id uuid, p_upheld boolean, p_return_shipping_fee_cents bigint DEFAULT 0, p_resolution_note text DEFAULT NULL::text) to "service_role";
revoke all on function public."respond_bundle_order_postponement"(p_bundle_order_id uuid, p_approve boolean) from public;
grant execute on function public."respond_bundle_order_postponement"(p_bundle_order_id uuid, p_approve boolean) to "authenticated";
grant execute on function public."respond_bundle_order_postponement"(p_bundle_order_id uuid, p_approve boolean) to "service_role";
revoke all on function public."respond_order_postponement"(p_order_id uuid, p_approve boolean) from public;
grant execute on function public."respond_order_postponement"(p_order_id uuid, p_approve boolean) to "authenticated";
grant execute on function public."respond_order_postponement"(p_order_id uuid, p_approve boolean) to "service_role";
revoke all on function public."retry_stuck_product_image_reviews"() from public;
grant execute on function public."retry_stuck_product_image_reviews"() to "service_role";
revoke all on function public."review_pro_seller_request"(p_request_id uuid, p_decision text, p_admin_note text DEFAULT NULL::text) from public;
grant execute on function public."review_pro_seller_request"(p_request_id uuid, p_decision text, p_admin_note text DEFAULT NULL::text) to "service_role";
grant execute on function public."review_pro_seller_request"(p_request_id uuid, p_decision text, p_admin_note text DEFAULT NULL::text) to "authenticated";
revoke all on function public."revoke_kenza_admin"(p_user_id uuid) from public;
grant execute on function public."revoke_kenza_admin"(p_user_id uuid) to "service_role";
grant execute on function public."revoke_kenza_admin"(p_user_id uuid) to "authenticated";
revoke all on function public."search_products"(search_query text DEFAULT ''::text, p_category_id uuid DEFAULT NULL::uuid, p_min_price numeric DEFAULT NULL::numeric, p_max_price numeric DEFAULT NULL::numeric, p_sort text DEFAULT 'relevance'::text, p_limit integer DEFAULT 20, p_offset integer DEFAULT 0) from public;
grant execute on function public."search_products"(search_query text DEFAULT ''::text, p_category_id uuid DEFAULT NULL::uuid, p_min_price numeric DEFAULT NULL::numeric, p_max_price numeric DEFAULT NULL::numeric, p_sort text DEFAULT 'relevance'::text, p_limit integer DEFAULT 20, p_offset integer DEFAULT 0) to "service_role";
grant execute on function public."search_products"(search_query text DEFAULT ''::text, p_category_id uuid DEFAULT NULL::uuid, p_min_price numeric DEFAULT NULL::numeric, p_max_price numeric DEFAULT NULL::numeric, p_sort text DEFAULT 'relevance'::text, p_limit integer DEFAULT 20, p_offset integer DEFAULT 0) to "authenticated";
grant execute on function public."search_products"(search_query text DEFAULT ''::text, p_category_id uuid DEFAULT NULL::uuid, p_min_price numeric DEFAULT NULL::numeric, p_max_price numeric DEFAULT NULL::numeric, p_sort text DEFAULT 'relevance'::text, p_limit integer DEFAULT 20, p_offset integer DEFAULT 0) to "anon";
revoke all on function public."seller_invite_add_image"(p_product_id uuid, p_storage_path text, p_sort_order integer DEFAULT 0) from public;
grant execute on function public."seller_invite_add_image"(p_product_id uuid, p_storage_path text, p_sort_order integer DEFAULT 0) to "authenticated";
grant execute on function public."seller_invite_add_image"(p_product_id uuid, p_storage_path text, p_sort_order integer DEFAULT 0) to "service_role";
revoke all on function public."seller_invite_create_product"(p_title text, p_description text, p_price numeric, p_category_id uuid, p_condition text, p_quantity integer DEFAULT 1, p_audience text DEFAULT 'all'::text, p_defects text DEFAULT NULL::text, p_brand text DEFAULT NULL::text, p_size text DEFAULT NULL::text) from public;
grant execute on function public."seller_invite_create_product"(p_title text, p_description text, p_price numeric, p_category_id uuid, p_condition text, p_quantity integer DEFAULT 1, p_audience text DEFAULT 'all'::text, p_defects text DEFAULT NULL::text, p_brand text DEFAULT NULL::text, p_size text DEFAULT NULL::text) to "authenticated";
grant execute on function public."seller_invite_create_product"(p_title text, p_description text, p_price numeric, p_category_id uuid, p_condition text, p_quantity integer DEFAULT 1, p_audience text DEFAULT 'all'::text, p_defects text DEFAULT NULL::text, p_brand text DEFAULT NULL::text, p_size text DEFAULT NULL::text) to "service_role";
revoke all on function public."seller_invite_create_store"(p_name text, p_type text, p_description text DEFAULT NULL::text, p_facebook text DEFAULT NULL::text, p_instagram text DEFAULT NULL::text) from public;
grant execute on function public."seller_invite_create_store"(p_name text, p_type text, p_description text DEFAULT NULL::text, p_facebook text DEFAULT NULL::text, p_instagram text DEFAULT NULL::text) to "authenticated";
grant execute on function public."seller_invite_create_store"(p_name text, p_type text, p_description text DEFAULT NULL::text, p_facebook text DEFAULT NULL::text, p_instagram text DEFAULT NULL::text) to "service_role";
revoke all on function public."seller_invite_status"() from public;
grant execute on function public."seller_invite_status"() to "authenticated";
grant execute on function public."seller_invite_status"() to "service_role";
revoke all on function public."set_ai_usage_admin_audit"() from public;
grant execute on function public."set_ai_usage_admin_audit"() to "authenticated";
grant execute on function public."set_ai_usage_admin_audit"() to "service_role";
revoke all on function public."set_auction_watch"(p_auction_id uuid, p_watch boolean) from public;
grant execute on function public."set_auction_watch"(p_auction_id uuid, p_watch boolean) to "authenticated";
grant execute on function public."set_auction_watch"(p_auction_id uuid, p_watch boolean) to "service_role";
revoke all on function public."set_bundle_order_expiry"() from public;
grant execute on function public."set_bundle_order_expiry"() to "service_role";
revoke all on function public."set_location_updated_at"() from public;
grant execute on function public."set_location_updated_at"() to "authenticated";
grant execute on function public."set_location_updated_at"() to "service_role";
revoke all on function public."set_payments_updated_at"() from public;
grant execute on function public."set_payments_updated_at"() to "service_role";
revoke all on function public."set_product_order_expiry"() from public;
grant execute on function public."set_product_order_expiry"() to "service_role";
grant execute on function public."set_product_order_expiry"() to "authenticated";
revoke all on function public."set_product_pickup_point"(p_product_id uuid, p_latitude double precision, p_longitude double precision) from public;
grant execute on function public."set_product_pickup_point"(p_product_id uuid, p_latitude double precision, p_longitude double precision) to "authenticated";
grant execute on function public."set_product_pickup_point"(p_product_id uuid, p_latitude double precision, p_longitude double precision) to "service_role";
revoke all on function public."set_seller_public_location_updated_at"() from public;
grant execute on function public."set_seller_public_location_updated_at"() to "service_role";
revoke all on function public."submit_pro_seller_request"(p_store_name text, p_store_type text, p_store_description text DEFAULT NULL::text) from public;
grant execute on function public."submit_pro_seller_request"(p_store_name text, p_store_type text, p_store_description text DEFAULT NULL::text) to "service_role";
grant execute on function public."submit_pro_seller_request"(p_store_name text, p_store_type text, p_store_description text DEFAULT NULL::text) to "authenticated";
revoke all on function public."submit_user_report"(p_product_id uuid, p_reason text, p_details text DEFAULT NULL::text) from public;
grant execute on function public."submit_user_report"(p_product_id uuid, p_reason text, p_details text DEFAULT NULL::text) to "authenticated";
grant execute on function public."submit_user_report"(p_product_id uuid, p_reason text, p_details text DEFAULT NULL::text) to "service_role";
revoke all on function public."sync_member_public_profile"() from public;
grant execute on function public."sync_member_public_profile"() to "service_role";
revoke all on function public."touch_last_active"() from public;
grant execute on function public."touch_last_active"() to "service_role";
grant execute on function public."touch_last_active"() to "authenticated";
revoke all on function public."unfreeze_my_account"() from public;
grant execute on function public."unfreeze_my_account"() to "authenticated";
grant execute on function public."unfreeze_my_account"() to "service_role";
revoke all on function public."validate_bundle_order_status_transition"() from public;
grant execute on function public."validate_bundle_order_status_transition"() to "service_role";
revoke all on function public."validate_product_offer_insert"() from public;
grant execute on function public."validate_product_offer_insert"() to "service_role";
grant execute on function public."validate_product_offer_insert"() to "authenticated";
revoke all on function public."validate_product_offer_status_transition"() from public;
grant execute on function public."validate_product_offer_status_transition"() to "authenticated";
grant execute on function public."validate_product_offer_status_transition"() to "service_role";
revoke all on function public."validate_product_order_insert"() from public;
grant execute on function public."validate_product_order_insert"() to "authenticated";
grant execute on function public."validate_product_order_insert"() to "service_role";
revoke all on function public."validate_product_order_status_transition"() from public;
grant execute on function public."validate_product_order_status_transition"() to "service_role";
revoke all on function public."validate_product_service_area"() from public;
grant execute on function public."validate_product_service_area"() to "service_role";
revoke all on function public."withdraw_marketing_consent"() from public;
grant execute on function public."withdraw_marketing_consent"() to "authenticated";
grant execute on function public."withdraw_marketing_consent"() to "service_role";
