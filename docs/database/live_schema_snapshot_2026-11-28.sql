-- KENZA LIVE DATABASE SCHEMA SNAPSHOT
-- Supabase project: mxdcfewkajwvtwtjoeia
-- Captured: 2026-11-28
-- Scope: application objects in public schema; RLS policies in public and storage.
-- Catalog-derived reference; not a complete pg_dump, backup, or guaranteed restore-ready cluster export.


-- TABLES, COLUMNS, DEFAULTS, IDENTITY, CHECKS, PKS, FKS, UNIQUE CONSTRAINTS
CREATE TABLE IF NOT EXISTS public.account_roles (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  role text NOT NULL,
  is_active boolean DEFAULT true NOT NULL,
  granted_by uuid,
  granted_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT account_roles_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE,
  CONSTRAINT account_roles_granted_by_fkey FOREIGN KEY (granted_by) REFERENCES auth.users(id) ON DELETE SET NULL,
  CONSTRAINT account_roles_pkey PRIMARY KEY (id),
  CONSTRAINT account_roles_role_check CHECK (role = ANY (ARRAY['buyer'::text, 'pro_seller'::text])),
  CONSTRAINT account_roles_user_id_role_key UNIQUE (user_id, role)
);

CREATE TABLE IF NOT EXISTS public.admin_accounts (
  user_id uuid NOT NULL,
  is_active boolean DEFAULT true NOT NULL,
  is_super_admin boolean DEFAULT false NOT NULL,
  granted_by uuid,
  granted_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT admin_accounts_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE RESTRICT,
  CONSTRAINT admin_accounts_pkey PRIMARY KEY (user_id),
  CONSTRAINT admin_accounts_granted_by_fkey FOREIGN KEY (granted_by) REFERENCES auth.users(id) ON DELETE SET NULL
);

CREATE TABLE IF NOT EXISTS public.ai_model_pricing (
  model text NOT NULL,
  input_cost_per_million_usd numeric(14,8),
  output_cost_per_million_usd numeric(14,8),
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_by uuid,
  scheduled_input_cost_per_million_usd numeric(14,8),
  scheduled_output_cost_per_million_usd numeric(14,8),
  scheduled_effective_at timestamp with time zone,
  CONSTRAINT ai_model_pricing_pkey PRIMARY KEY (model),
  CONSTRAINT ai_model_pricing_scheduled_nonnegative CHECK ((scheduled_input_cost_per_million_usd IS NULL OR scheduled_input_cost_per_million_usd >= 0::numeric) AND (scheduled_output_cost_per_million_usd IS NULL OR scheduled_output_cost_per_million_usd >= 0::numeric)),
  CONSTRAINT ai_model_pricing_nonnegative CHECK ((input_cost_per_million_usd IS NULL OR input_cost_per_million_usd >= 0::numeric) AND (output_cost_per_million_usd IS NULL OR output_cost_per_million_usd >= 0::numeric)),
  CONSTRAINT ai_model_pricing_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES auth.users(id) ON DELETE SET NULL
);

CREATE TABLE IF NOT EXISTS public.ai_usage_events (
  id bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  user_id uuid NOT NULL,
  service_key text NOT NULL,
  request_id uuid NOT NULL,
  attempt_no smallint NOT NULL,
  model text NOT NULL,
  tier text NOT NULL,
  consumed_at timestamp with time zone DEFAULT now() NOT NULL,
  finished_at timestamp with time zone,
  provider_http_status integer,
  succeeded boolean,
  input_tokens bigint,
  output_tokens bigint,
  estimated_cost_usd numeric(14,8),
  CONSTRAINT ai_usage_events_tokens_nonnegative CHECK ((input_tokens IS NULL OR input_tokens >= 0) AND (output_tokens IS NULL OR output_tokens >= 0)),
  CONSTRAINT ai_usage_events_model_check CHECK (model = ANY (ARRAY['gemini-3.8-flash'::text, 'gemini-3.5-flash-lite'::text])),
  CONSTRAINT ai_usage_events_user_id_service_key_request_id_attempt_no_key UNIQUE (user_id, service_key, request_id, attempt_no),
  CONSTRAINT ai_usage_events_attempt_no_check CHECK (attempt_no >= 1 AND attempt_no <= 20),
  CONSTRAINT ai_usage_events_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE,
  CONSTRAINT ai_usage_events_pkey PRIMARY KEY (id),
  CONSTRAINT ai_usage_events_service_key_check CHECK (service_key = ANY (ARRAY['product_suggestions'::text, 'image_review'::text, 'image_search'::text])),
  CONSTRAINT ai_usage_events_tier_check CHECK (tier = ANY (ARRAY['individual'::text, 'pro_seller'::text]))
);

CREATE TABLE IF NOT EXISTS public.ai_usage_limits (
  service_key text NOT NULL,
  individual_daily_limit integer DEFAULT 25 NOT NULL,
  pro_seller_daily_limit integer DEFAULT 50 NOT NULL,
  requests_per_minute integer DEFAULT 3 NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_by uuid,
  CONSTRAINT ai_usage_limits_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES auth.users(id) ON DELETE SET NULL,
  CONSTRAINT ai_usage_limits_individual_daily_limit_check CHECK (individual_daily_limit >= 1 AND individual_daily_limit <= 10000),
  CONSTRAINT ai_usage_limits_pkey PRIMARY KEY (service_key),
  CONSTRAINT ai_usage_limits_pro_seller_daily_limit_check CHECK (pro_seller_daily_limit >= 1 AND pro_seller_daily_limit <= 20000),
  CONSTRAINT ai_usage_limits_requests_per_minute_check CHECK (requests_per_minute >= 1 AND requests_per_minute <= 60),
  CONSTRAINT ai_usage_limits_service_key_check CHECK (service_key = ANY (ARRAY['product_suggestions'::text, 'image_review'::text, 'image_search'::text]))
);

CREATE TABLE IF NOT EXISTS public.ai_usage_settings (
  id smallint DEFAULT 1 NOT NULL,
  monthly_budget_usd numeric(12,2),
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_by uuid,
  CONSTRAINT ai_usage_settings_id_check CHECK (id = 1),
  CONSTRAINT ai_usage_settings_budget_nonnegative CHECK (monthly_budget_usd IS NULL OR monthly_budget_usd >= 0::numeric),
  CONSTRAINT ai_usage_settings_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES auth.users(id) ON DELETE SET NULL,
  CONSTRAINT ai_usage_settings_pkey PRIMARY KEY (id)
);

CREATE TABLE IF NOT EXISTS public.categories (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  parent_id uuid,
  name_ar text NOT NULL,
  name_en text NOT NULL,
  slug text NOT NULL,
  sort_order integer DEFAULT 0 NOT NULL,
  is_active boolean DEFAULT true NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  name_fr text NOT NULL,
  search_name_ar_normalized text GENERATED ALWAYS AS (normalize_search_text(name_ar)) STORED,
  search_name_en_normalized text GENERATED ALWAYS AS (normalize_search_text(name_en)) STORED,
  search_name_fr_normalized text GENERATED ALWAYS AS (normalize_search_text(name_fr)) STORED,
  CONSTRAINT categories_pkey PRIMARY KEY (id),
  CONSTRAINT categories_name_ar_not_blank CHECK (length(TRIM(BOTH FROM name_ar)) > 0),
  CONSTRAINT categories_name_en_not_blank CHECK (length(TRIM(BOTH FROM name_en)) > 0),
  CONSTRAINT categories_name_fr_not_blank CHECK (btrim(name_fr) <> ''::text),
  CONSTRAINT categories_names_all_languages_not_blank CHECK (btrim(name_ar) <> ''::text AND btrim(name_en) <> ''::text AND btrim(name_fr) <> ''::text),
  CONSTRAINT categories_slug_key UNIQUE (slug),
  CONSTRAINT categories_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES categories(id) ON DELETE SET NULL,
  CONSTRAINT categories_slug_not_blank CHECK (length(TRIM(BOTH FROM slug)) > 0)
);

CREATE TABLE IF NOT EXISTS public.conversations (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  product_id uuid NOT NULL,
  buyer_id uuid NOT NULL,
  seller_id uuid NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  last_message_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT conversations_distinct_parties CHECK (buyer_id <> seller_id),
  CONSTRAINT conversations_seller_id_fkey FOREIGN KEY (seller_id) REFERENCES auth.users(id) ON DELETE RESTRICT,
  CONSTRAINT conversations_product_id_fkey FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE RESTRICT,
  CONSTRAINT conversations_unique_product_pair UNIQUE (product_id, buyer_id, seller_id),
  CONSTRAINT conversations_pkey PRIMARY KEY (id),
  CONSTRAINT conversations_buyer_id_fkey FOREIGN KEY (buyer_id) REFERENCES auth.users(id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS public.device_tokens (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  token text NOT NULL,
  platform text NOT NULL,
  is_active boolean DEFAULT true NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  last_seen_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT device_tokens_pkey PRIMARY KEY (id),
  CONSTRAINT device_tokens_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE,
  CONSTRAINT device_tokens_token_key UNIQUE (token),
  CONSTRAINT device_tokens_platform_check CHECK (platform = ANY (ARRAY['android'::text, 'ios'::text]))
);

CREATE TABLE IF NOT EXISTS public.favorites (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  product_id uuid NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT favorites_product_id_fkey FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE,
  CONSTRAINT favorites_user_product_unique UNIQUE (user_id, product_id),
  CONSTRAINT favorites_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE,
  CONSTRAINT favorites_pkey PRIMARY KEY (id)
);

CREATE TABLE IF NOT EXISTS public.gender_change_requests (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  member_id uuid NOT NULL,
  current_gender text NOT NULL,
  requested_gender text NOT NULL,
  reason text,
  status text DEFAULT 'pending'::text NOT NULL,
  reviewed_by uuid,
  reviewed_at timestamp with time zone,
  admin_note text,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT gender_change_requests_pkey PRIMARY KEY (id),
  CONSTRAINT gender_change_requests_member_id_fkey FOREIGN KEY (member_id) REFERENCES auth.users(id) ON DELETE CASCADE,
  CONSTRAINT gender_change_requests_current_gender_check CHECK (current_gender = ANY (ARRAY['male'::text, 'female'::text])),
  CONSTRAINT gender_change_must_differ CHECK (current_gender <> requested_gender),
  CONSTRAINT gender_change_requests_requested_gender_check CHECK (requested_gender = ANY (ARRAY['male'::text, 'female'::text])),
  CONSTRAINT gender_change_requests_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES auth.users(id) ON DELETE SET NULL,
  CONSTRAINT gender_change_requests_status_check CHECK (status = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text]))
);

CREATE TABLE IF NOT EXISTS public.member_public_profiles (
  id uuid NOT NULL,
  first_name text DEFAULT 'عضو كنزة هب'::text NOT NULL,
  avatar_url text,
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT member_public_profiles_id_fkey FOREIGN KEY (id) REFERENCES profiles(id) ON DELETE CASCADE,
  CONSTRAINT member_public_profiles_pkey PRIMARY KEY (id)
);

CREATE TABLE IF NOT EXISTS public.messages (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  conversation_id uuid NOT NULL,
  sender_id uuid NOT NULL,
  body text NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  read_at timestamp with time zone,
  CONSTRAINT messages_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE RESTRICT,
  CONSTRAINT messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES auth.users(id) ON DELETE RESTRICT,
  CONSTRAINT messages_pkey PRIMARY KEY (id),
  CONSTRAINT messages_body_check CHECK (length(TRIM(BOTH FROM body)) >= 1 AND length(TRIM(BOTH FROM body)) <= 4000)
);

CREATE TABLE IF NOT EXISTS public.notifications (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  type text NOT NULL,
  title text NOT NULL,
  body text NOT NULL,
  data jsonb DEFAULT '{}'::jsonb NOT NULL,
  event_key text NOT NULL,
  is_read boolean DEFAULT false NOT NULL,
  read_at timestamp with time zone,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT notifications_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE,
  CONSTRAINT notifications_type_check CHECK (type = ANY (ARRAY['new_message'::text, 'new_offer'::text, 'offer_accepted'::text, 'offer_rejected'::text, 'new_order'::text, 'order_accepted'::text, 'order_rejected'::text, 'order_updated'::text, 'order_reminder'::text, 'order_expired'::text, 'order_delivered'::text, 'order_completed'::text])),
  CONSTRAINT notifications_pkey PRIMARY KEY (id),
  CONSTRAINT notifications_event_key_key UNIQUE (event_key)
);

CREATE TABLE IF NOT EXISTS public.pro_seller_requests (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  requested_store_name text NOT NULL,
  store_type text NOT NULL,
  store_description text,
  status text DEFAULT 'pending'::text NOT NULL,
  admin_note text,
  reviewed_by uuid,
  reviewed_at timestamp with time zone,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT pro_seller_requests_store_description_check CHECK (store_description IS NULL OR char_length(btrim(store_description)) <= 1000),
  CONSTRAINT pro_seller_request_review_consistency CHECK (status = 'pending'::text AND reviewed_by IS NULL AND reviewed_at IS NULL OR status <> 'pending'::text AND reviewed_by IS NOT NULL AND reviewed_at IS NOT NULL),
  CONSTRAINT pro_seller_requests_admin_note_check CHECK (admin_note IS NULL OR char_length(btrim(admin_note)) <= 1000),
  CONSTRAINT pro_seller_requests_pkey PRIMARY KEY (id),
  CONSTRAINT pro_seller_requests_requested_store_name_check CHECK (char_length(btrim(requested_store_name)) >= 2 AND char_length(btrim(requested_store_name)) <= 100),
  CONSTRAINT pro_seller_requests_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES auth.users(id) ON DELETE SET NULL,
  CONSTRAINT pro_seller_requests_status_check CHECK (status = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text, 'withdrawn'::text])),
  CONSTRAINT pro_seller_requests_store_type_check CHECK (store_type = ANY (ARRAY['wekala_markets'::text, 'social_stores'::text, 'kenza_stock'::text, 'local_brands'::text, 'wekala_corner'::text, 'online_store'::text, 'individual_seller'::text, 'physical_shop'::text])),
  CONSTRAINT pro_seller_requests_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS public.product_images (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  product_id uuid NOT NULL,
  storage_path text NOT NULL,
  alt_text text,
  sort_order integer DEFAULT 0 NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT product_images_storage_path_not_blank CHECK (length(TRIM(BOTH FROM storage_path)) > 0),
  CONSTRAINT product_images_product_id_fkey FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE,
  CONSTRAINT product_images_storage_path_key UNIQUE (storage_path),
  CONSTRAINT product_images_pkey PRIMARY KEY (id)
);

CREATE TABLE IF NOT EXISTS public.product_moderation (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  product_id uuid,
  owner_id uuid NOT NULL,
  status text DEFAULT 'pending'::text NOT NULL,
  result jsonb,
  reviewed_at timestamp with time zone,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT product_moderation_product_id_fkey FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE SET NULL,
  CONSTRAINT product_moderation_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES auth.users(id) ON DELETE CASCADE,
  CONSTRAINT product_moderation_pkey PRIMARY KEY (id),
  CONSTRAINT product_moderation_product_id_key UNIQUE (product_id),
  CONSTRAINT product_moderation_status_check CHECK (status = ANY (ARRAY['pending'::text, 'processing'::text, 'approved'::text, 'rejected'::text, 'review_required'::text]))
);

CREATE TABLE IF NOT EXISTS public.product_offers (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  product_id uuid NOT NULL,
  buyer_id uuid NOT NULL,
  seller_id uuid NOT NULL,
  offered_price numeric(12,2) NOT NULL,
  currency text DEFAULT 'EGP'::text NOT NULL,
  status text DEFAULT 'pending'::text NOT NULL,
  message text,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT product_offers_currency_check CHECK (currency ~ '^[A-Z]{3}$'::text),
  CONSTRAINT product_offers_distinct_parties CHECK (buyer_id <> seller_id),
  CONSTRAINT product_offers_offered_price_check CHECK (offered_price > 0::numeric),
  CONSTRAINT product_offers_pkey PRIMARY KEY (id),
  CONSTRAINT product_offers_product_id_fkey FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE RESTRICT,
  CONSTRAINT product_offers_seller_id_fkey FOREIGN KEY (seller_id) REFERENCES auth.users(id) ON DELETE RESTRICT,
  CONSTRAINT product_offers_status_check CHECK (status = ANY (ARRAY['pending'::text, 'accepted'::text, 'rejected'::text, 'withdrawn'::text, 'expired'::text])),
  CONSTRAINT product_offers_buyer_id_fkey FOREIGN KEY (buyer_id) REFERENCES auth.users(id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS public.product_orders (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  product_id uuid NOT NULL,
  buyer_id uuid NOT NULL,
  seller_id uuid NOT NULL,
  agreed_price numeric(12,2) NOT NULL,
  currency text DEFAULT 'EGP'::text NOT NULL,
  status text DEFAULT 'pending'::text NOT NULL,
  buyer_note text,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  expires_at timestamp with time zone,
  reminder_sent_at timestamp with time zone,
  variant_id uuid,
  quantity integer DEFAULT 1 NOT NULL,
  variant_color text,
  variant_size text,
  hold_expires_at timestamp with time zone,
  postponement_requested_at timestamp with time zone,
  postponement_requested_until timestamp with time zone,
  postponement_extension_count integer DEFAULT 0 NOT NULL,
  stock_restored_at timestamp with time zone,
  cancellation_reason text,
  cancellation_note text,
  CONSTRAINT product_orders_buyer_id_fkey FOREIGN KEY (buyer_id) REFERENCES auth.users(id) ON DELETE RESTRICT,
  CONSTRAINT product_orders_variant_product_fk FOREIGN KEY (variant_id, product_id) REFERENCES product_variants(id, product_id) ON DELETE RESTRICT,
  CONSTRAINT product_orders_status_check CHECK (status = ANY (ARRAY['pending'::text, 'accepted'::text, 'rejected'::text, 'cancelled'::text, 'delivered'::text, 'completed'::text, 'expired'::text])),
  CONSTRAINT product_orders_seller_id_fkey FOREIGN KEY (seller_id) REFERENCES auth.users(id) ON DELETE RESTRICT,
  CONSTRAINT product_orders_quantity_positive CHECK (quantity > 0),
  CONSTRAINT product_orders_product_id_fkey FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE RESTRICT,
  CONSTRAINT product_orders_pkey PRIMARY KEY (id),
  CONSTRAINT product_orders_distinct_parties CHECK (buyer_id <> seller_id),
  CONSTRAINT product_orders_currency_check CHECK (currency ~ '^[A-Z]{3}$'::text),
  CONSTRAINT product_orders_agreed_price_check CHECK (agreed_price > 0::numeric)
);

CREATE TABLE IF NOT EXISTS public.product_variants (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  product_id uuid NOT NULL,
  color text,
  size text,
  quantity integer NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT product_variants_color_or_size CHECK (color IS NOT NULL OR size IS NOT NULL),
  CONSTRAINT product_variants_quantity_check CHECK (quantity >= 0),
  CONSTRAINT product_variants_product_id_fkey FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE,
  CONSTRAINT product_variants_pkey PRIMARY KEY (id),
  CONSTRAINT product_variants_id_product_unique UNIQUE (id, product_id)
);

CREATE TABLE IF NOT EXISTS public.products (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  owner_id uuid NOT NULL,
  category_id uuid,
  title text NOT NULL,
  description text,
  price numeric(12,2) NOT NULL,
  currency text DEFAULT 'EGP'::text NOT NULL,
  status text DEFAULT 'draft'::text NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  audience text DEFAULT 'all'::text NOT NULL,
  custom_category_name text,
  search_title_normalized text GENERATED ALWAYS AS (normalize_search_text(title)) STORED,
  search_description_normalized text GENERATED ALWAYS AS (normalize_search_text(COALESCE(description, ''::text))) STORED,
  search_custom_category_normalized text GENERATED ALWAYS AS (normalize_search_text(COALESCE(custom_category_name, ''::text))) STORED,
  has_variants boolean DEFAULT false NOT NULL,
  reserved_by_order_id uuid,
  CONSTRAINT products_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES auth.users(id) ON DELETE CASCADE,
  CONSTRAINT products_audience_check CHECK (audience = ANY (ARRAY['all'::text, 'men_only'::text, 'women_only'::text])),
  CONSTRAINT products_category_id_fkey FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE SET NULL,
  CONSTRAINT products_currency_code CHECK (currency ~ '^[A-Z]{3}$'::text),
  CONSTRAINT products_custom_category_name_length CHECK (custom_category_name IS NULL OR length(btrim(custom_category_name)) >= 1 AND length(btrim(custom_category_name)) <= 80),
  CONSTRAINT products_pkey PRIMARY KEY (id),
  CONSTRAINT products_price_check CHECK (price >= 0::numeric),
  CONSTRAINT products_status_check CHECK (status = ANY (ARRAY['draft'::text, 'published'::text, 'archived'::text])),
  CONSTRAINT products_title_not_blank CHECK (length(TRIM(BOTH FROM title)) > 0)
);

CREATE TABLE IF NOT EXISTS public.profiles (
  id uuid NOT NULL,
  display_name text,
  avatar_url text,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  gender text,
  CONSTRAINT profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE,
  CONSTRAINT profiles_gender_check CHECK (gender = ANY (ARRAY['male'::text, 'female'::text])),
  CONSTRAINT profiles_pkey PRIMARY KEY (id)
);

CREATE TABLE IF NOT EXISTS public.push_notification_deliveries (
  notification_id uuid NOT NULL,
  device_token_id uuid NOT NULL,
  status text DEFAULT 'processing'::text NOT NULL,
  attempts integer DEFAULT 1 NOT NULL,
  claimed_at timestamp with time zone DEFAULT now() NOT NULL,
  sent_at timestamp with time zone,
  last_error text,
  CONSTRAINT push_notification_deliveries_attempts_check CHECK (attempts > 0),
  CONSTRAINT push_notification_deliveries_status_check CHECK (status = ANY (ARRAY['processing'::text, 'sent'::text, 'failed'::text])),
  CONSTRAINT push_notification_deliveries_pkey PRIMARY KEY (notification_id, device_token_id),
  CONSTRAINT push_notification_deliveries_notification_id_fkey FOREIGN KEY (notification_id) REFERENCES notifications(id) ON DELETE CASCADE,
  CONSTRAINT push_notification_deliveries_device_token_id_fkey FOREIGN KEY (device_token_id) REFERENCES device_tokens(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS public.search_synonyms (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  canonical_term text NOT NULL,
  alias_term text NOT NULL,
  language_code text NOT NULL,
  category_id uuid,
  is_active boolean DEFAULT true NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  normalized_canonical text GENERATED ALWAYS AS (normalize_search_text(canonical_term)) STORED,
  normalized_alias text GENERATED ALWAYS AS (normalize_search_text(alias_term)) STORED,
  CONSTRAINT search_synonyms_alias_length CHECK (char_length(btrim(alias_term)) >= 2 AND char_length(btrim(alias_term)) <= 100),
  CONSTRAINT search_synonyms_language_code_check CHECK (language_code = ANY (ARRAY['ar'::text, 'en'::text, 'fr'::text])),
  CONSTRAINT search_synonyms_canonical_length CHECK (char_length(btrim(canonical_term)) >= 2 AND char_length(btrim(canonical_term)) <= 100),
  CONSTRAINT search_synonyms_category_id_fkey FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE CASCADE,
  CONSTRAINT search_synonyms_pkey PRIMARY KEY (id),
  CONSTRAINT search_synonyms_not_identical CHECK (normalized_canonical <> normalized_alias)
);

CREATE TABLE IF NOT EXISTS public.seller_phone_badge_status (
  seller_id uuid NOT NULL,
  verified_at timestamp with time zone NOT NULL,
  CONSTRAINT seller_phone_badge_status_pkey PRIMARY KEY (seller_id),
  CONSTRAINT seller_phone_badge_status_seller_id_fkey FOREIGN KEY (seller_id) REFERENCES auth.users(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS public.seller_public_locations (
  seller_id uuid NOT NULL,
  governorate text NOT NULL,
  city text NOT NULL,
  area text,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT seller_public_locations_governorate_check CHECK (char_length(btrim(governorate)) >= 2 AND char_length(btrim(governorate)) <= 80),
  CONSTRAINT seller_public_locations_pkey PRIMARY KEY (seller_id),
  CONSTRAINT seller_public_locations_seller_id_fkey FOREIGN KEY (seller_id) REFERENCES auth.users(id) ON DELETE CASCADE,
  CONSTRAINT seller_public_locations_area_check CHECK (area IS NULL OR char_length(btrim(area)) >= 2 AND char_length(btrim(area)) <= 100),
  CONSTRAINT seller_public_locations_city_check CHECK (char_length(btrim(city)) >= 2 AND char_length(btrim(city)) <= 100)
);

CREATE TABLE IF NOT EXISTS public.seller_reviews (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  order_id uuid NOT NULL,
  buyer_id uuid NOT NULL,
  seller_id uuid NOT NULL,
  rating smallint NOT NULL,
  comment text,
  status text DEFAULT 'published'::text NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT seller_reviews_distinct_parties CHECK (buyer_id <> seller_id),
  CONSTRAINT seller_reviews_order_id_fkey FOREIGN KEY (order_id) REFERENCES product_orders(id) ON DELETE RESTRICT,
  CONSTRAINT seller_reviews_order_id_key UNIQUE (order_id),
  CONSTRAINT seller_reviews_seller_id_fkey FOREIGN KEY (seller_id) REFERENCES auth.users(id) ON DELETE RESTRICT,
  CONSTRAINT seller_reviews_buyer_id_fkey FOREIGN KEY (buyer_id) REFERENCES auth.users(id) ON DELETE RESTRICT,
  CONSTRAINT seller_reviews_comment_check CHECK (comment IS NULL OR char_length(btrim(comment)) >= 1 AND char_length(btrim(comment)) <= 1000),
  CONSTRAINT seller_reviews_pkey PRIMARY KEY (id),
  CONSTRAINT seller_reviews_status_check CHECK (status = ANY (ARRAY['published'::text, 'hidden'::text])),
  CONSTRAINT seller_reviews_rating_check CHECK (rating >= 1 AND rating <= 5)
);

CREATE TABLE IF NOT EXISTS public.seller_verifications (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  seller_id uuid NOT NULL,
  verification_type text NOT NULL,
  status text DEFAULT 'pending'::text NOT NULL,
  submitted_at timestamp with time zone DEFAULT now() NOT NULL,
  reviewed_at timestamp with time zone,
  reviewed_by uuid,
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT seller_verifications_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES auth.users(id) ON DELETE SET NULL,
  CONSTRAINT seller_verifications_review_metadata_check CHECK (status = 'pending'::text AND reviewed_at IS NULL AND reviewed_by IS NULL OR status <> 'pending'::text AND reviewed_at IS NOT NULL AND reviewed_by IS NOT NULL),
  CONSTRAINT seller_verifications_pkey PRIMARY KEY (id),
  CONSTRAINT seller_verifications_verification_type_check CHECK (verification_type = ANY (ARRAY['identity'::text, 'store'::text])),
  CONSTRAINT seller_verifications_status_check CHECK (status = ANY (ARRAY['pending'::text, 'verified'::text, 'rejected'::text, 'revoked'::text])),
  CONSTRAINT seller_verifications_seller_id_fkey FOREIGN KEY (seller_id) REFERENCES auth.users(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS public.stores (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  owner_id uuid NOT NULL,
  store_name text NOT NULL,
  store_type text NOT NULL,
  description text,
  logo_url text,
  banner_url text,
  status text DEFAULT 'active'::text NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT stores_owner_id_key UNIQUE (owner_id),
  CONSTRAINT stores_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES auth.users(id) ON DELETE RESTRICT,
  CONSTRAINT stores_status_check CHECK (status = ANY (ARRAY['active'::text, 'suspended'::text])),
  CONSTRAINT stores_description_check CHECK (description IS NULL OR char_length(btrim(description)) <= 1000),
  CONSTRAINT stores_store_name_check CHECK (char_length(btrim(store_name)) >= 2 AND char_length(btrim(store_name)) <= 100),
  CONSTRAINT stores_store_type_check CHECK (store_type = ANY (ARRAY['wekala_markets'::text, 'social_stores'::text, 'kenza_stock'::text, 'local_brands'::text, 'wekala_corner'::text, 'online_store'::text, 'individual_seller'::text, 'physical_shop'::text])),
  CONSTRAINT stores_pkey PRIMARY KEY (id)
);

-- NON-CONSTRAINT INDEXES
CREATE INDEX account_roles_user_active_idx ON public.account_roles USING btree (user_id, is_active);
CREATE INDEX ai_model_pricing_updated_by_idx ON public.ai_model_pricing USING btree (updated_by);
CREATE INDEX ai_usage_events_user_service_day_idx ON public.ai_usage_events USING btree (user_id, service_key, consumed_at DESC);
CREATE INDEX ai_usage_events_consumed_at_idx ON public.ai_usage_events USING btree (consumed_at DESC);
CREATE INDEX ai_usage_limits_updated_by_idx ON public.ai_usage_limits USING btree (updated_by);
CREATE INDEX ai_usage_settings_updated_by_idx ON public.ai_usage_settings USING btree (updated_by);
CREATE INDEX categories_parent_id_idx ON public.categories USING btree (parent_id);
CREATE INDEX categories_parent_sort_order_idx ON public.categories USING btree (parent_id, sort_order) WHERE is_active;
CREATE INDEX categories_search_name_ar_trgm_idx ON public.categories USING gin (search_name_ar_normalized gin_trgm_ops) WHERE is_active;
CREATE INDEX categories_search_name_en_trgm_idx ON public.categories USING gin (search_name_en_normalized gin_trgm_ops) WHERE is_active;
CREATE INDEX categories_search_name_fr_trgm_idx ON public.categories USING gin (search_name_fr_normalized gin_trgm_ops) WHERE is_active;
CREATE INDEX conversations_buyer_last_message_idx ON public.conversations USING btree (buyer_id, last_message_at DESC);
CREATE INDEX conversations_seller_last_message_idx ON public.conversations USING btree (seller_id, last_message_at DESC);
CREATE INDEX device_tokens_user_active_idx ON public.device_tokens USING btree (user_id) WHERE (is_active = true);
CREATE INDEX favorites_user_created_at_idx ON public.favorites USING btree (user_id, created_at DESC);
CREATE INDEX favorites_product_id_idx ON public.favorites USING btree (product_id);
CREATE INDEX gender_change_requests_member_created_idx ON public.gender_change_requests USING btree (member_id, created_at DESC);
CREATE UNIQUE INDEX gender_change_requests_one_pending_per_member ON public.gender_change_requests USING btree (member_id) WHERE (status = 'pending'::text);
CREATE INDEX gender_change_requests_reviewed_by_idx ON public.gender_change_requests USING btree (reviewed_by);
CREATE INDEX messages_conversation_created_idx ON public.messages USING btree (conversation_id, created_at);
CREATE INDEX messages_sender_id_idx ON public.messages USING btree (sender_id);
CREATE INDEX notifications_user_created_idx ON public.notifications USING btree (user_id, created_at DESC);
CREATE INDEX notifications_user_unread_idx ON public.notifications USING btree (user_id, created_at DESC) WHERE (is_read = false);
CREATE UNIQUE INDEX pro_seller_one_pending_request_per_user ON public.pro_seller_requests USING btree (user_id) WHERE (status = 'pending'::text);
CREATE INDEX pro_seller_requests_status_created_idx ON public.pro_seller_requests USING btree (status, created_at DESC);
CREATE INDEX product_images_product_sort_idx ON public.product_images USING btree (product_id, sort_order);
CREATE INDEX product_moderation_owner_created_idx ON public.product_moderation USING btree (owner_id, created_at DESC);
CREATE INDEX product_offers_buyer_created_idx ON public.product_offers USING btree (buyer_id, created_at DESC);
CREATE INDEX product_offers_seller_created_idx ON public.product_offers USING btree (seller_id, created_at DESC);
CREATE INDEX product_offers_product_id_idx ON public.product_offers USING btree (product_id);
CREATE INDEX product_orders_buyer_created_idx ON public.product_orders USING btree (buyer_id, created_at DESC);
CREATE INDEX product_orders_seller_created_idx ON public.product_orders USING btree (seller_id, created_at DESC);
CREATE INDEX product_orders_product_id_idx ON public.product_orders USING btree (product_id);
CREATE UNIQUE INDEX product_orders_one_pending_per_buyer_product ON public.product_orders USING btree (product_id, buyer_id) WHERE (status = 'pending'::text);
CREATE UNIQUE INDEX product_orders_one_successful_order_per_product ON public.product_orders USING btree (product_id) WHERE ((variant_id IS NULL) AND (status = ANY (ARRAY['accepted'::text, 'delivered'::text, 'completed'::text])));
CREATE INDEX product_orders_variant_product_idx ON public.product_orders USING btree (variant_id, product_id);
CREATE INDEX product_orders_accepted_hold_expiry_idx ON public.product_orders USING btree (hold_expires_at) WHERE (status = 'accepted'::text);
CREATE UNIQUE INDEX product_variants_unique_combination ON public.product_variants USING btree (product_id, lower(COALESCE(color, ''::text)), lower(COALESCE(size, ''::text)));
CREATE INDEX products_owner_id_idx ON public.products USING btree (owner_id);
CREATE INDEX products_category_id_idx ON public.products USING btree (category_id);
CREATE INDEX products_public_listing_idx ON public.products USING btree (created_at DESC) WHERE (status = 'published'::text);
CREATE INDEX products_search_title_trgm_idx ON public.products USING gin (search_title_normalized gin_trgm_ops) WHERE (status = 'published'::text);
CREATE INDEX products_search_description_trgm_idx ON public.products USING gin (search_description_normalized gin_trgm_ops) WHERE (status = 'published'::text);
CREATE INDEX products_search_custom_category_trgm_idx ON public.products USING gin (search_custom_category_normalized gin_trgm_ops) WHERE (status = 'published'::text);
CREATE INDEX products_public_price_idx ON public.products USING btree (price) WHERE (status = 'published'::text);
CREATE INDEX products_public_category_price_idx ON public.products USING btree (category_id, price) WHERE (status = 'published'::text);
CREATE UNIQUE INDEX search_synonyms_alias_unique_idx ON public.search_synonyms USING btree (language_code, normalized_alias, COALESCE(category_id, '00000000-0000-0000-0000-000000000000'::uuid));
CREATE INDEX search_synonyms_alias_trgm_idx ON public.search_synonyms USING gin (normalized_alias gin_trgm_ops) WHERE is_active;
CREATE INDEX search_synonyms_category_id_idx ON public.search_synonyms USING btree (category_id);
CREATE INDEX seller_reviews_seller_created_idx ON public.seller_reviews USING btree (seller_id, created_at DESC) WHERE (status = 'published'::text);
CREATE UNIQUE INDEX seller_verifications_one_pending_idx ON public.seller_verifications USING btree (seller_id, verification_type) WHERE (status = 'pending'::text);
CREATE INDEX seller_verifications_verified_idx ON public.seller_verifications USING btree (seller_id, verification_type) WHERE (status = 'verified'::text);

-- RLS POLICIES: PUBLIC AND STORAGE
CREATE POLICY "Users can read their own account roles or admins can read all" ON public.account_roles AS permissive FOR SELECT TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) OR is_kenza_admin()));
CREATE POLICY "Admins can read admin registry" ON public.admin_accounts AS permissive FOR SELECT TO authenticated USING (is_kenza_admin());
CREATE POLICY "Kenza admins read AI model pricing" ON public.ai_model_pricing AS permissive FOR SELECT TO authenticated USING (( SELECT is_kenza_admin() AS is_kenza_admin));
CREATE POLICY "Kenza admins update AI model pricing" ON public.ai_model_pricing AS permissive FOR UPDATE TO authenticated USING (( SELECT is_kenza_admin() AS is_kenza_admin)) WITH CHECK (( SELECT is_kenza_admin() AS is_kenza_admin));
CREATE POLICY "Kenza admins read AI usage events" ON public.ai_usage_events AS permissive FOR SELECT TO authenticated USING (( SELECT is_kenza_admin() AS is_kenza_admin));
CREATE POLICY "Kenza admins read AI usage limits" ON public.ai_usage_limits AS permissive FOR SELECT TO authenticated USING (( SELECT is_kenza_admin() AS is_kenza_admin));
CREATE POLICY "Kenza admins update AI usage limits" ON public.ai_usage_limits AS permissive FOR UPDATE TO authenticated USING (( SELECT is_kenza_admin() AS is_kenza_admin)) WITH CHECK (( SELECT is_kenza_admin() AS is_kenza_admin));
CREATE POLICY "Kenza admins read AI usage settings" ON public.ai_usage_settings AS permissive FOR SELECT TO authenticated USING (( SELECT is_kenza_admin() AS is_kenza_admin));
CREATE POLICY "Kenza admins update AI usage settings" ON public.ai_usage_settings AS permissive FOR UPDATE TO authenticated USING (( SELECT is_kenza_admin() AS is_kenza_admin)) WITH CHECK (( SELECT is_kenza_admin() AS is_kenza_admin));
CREATE POLICY "Anyone can read active categories" ON public.categories AS permissive FOR SELECT TO anon, authenticated USING ((is_active = true));
CREATE POLICY "Buyer can start conversation with product seller" ON public.conversations AS permissive FOR INSERT TO authenticated WITH CHECK (((( SELECT auth.uid() AS uid) = buyer_id) AND (buyer_id <> seller_id) AND (EXISTS ( SELECT 1
   FROM (products p
     JOIN profiles buyer ON ((buyer.id = conversations.buyer_id)))
  WHERE ((p.id = conversations.product_id) AND (p.owner_id = conversations.seller_id) AND (p.status = 'published'::text) AND (buyer.gender IS NOT NULL) AND ((p.audience = 'all'::text) OR ((p.audience = 'women_only'::text) AND (buyer.gender = 'female'::text)) OR ((p.audience = 'men_only'::text) AND (buyer.gender = 'male'::text))))))));
CREATE POLICY "Conversation participants can read conversations" ON public.conversations AS permissive FOR SELECT TO authenticated USING (((seller_id = ( SELECT auth.uid() AS uid)) OR ((buyer_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM (products p
     JOIN profiles buyer ON ((buyer.id = conversations.buyer_id)))
  WHERE ((p.id = conversations.product_id) AND ((p.audience = 'all'::text) OR ((p.audience = 'women_only'::text) AND (buyer.gender = 'female'::text)) OR ((p.audience = 'men_only'::text) AND (buyer.gender = 'male'::text)))))))));
CREATE POLICY "Users manage own device tokens" ON public.device_tokens AS permissive FOR ALL TO authenticated USING ((( SELECT auth.uid() AS uid) = user_id)) WITH CHECK ((( SELECT auth.uid() AS uid) = user_id));
CREATE POLICY "Users can add their own favorites" ON public.favorites AS permissive FOR INSERT TO authenticated WITH CHECK (((( SELECT auth.uid() AS uid) = user_id) AND (EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = favorites.product_id) AND (p.status = 'published'::text))))));
CREATE POLICY "Users can remove their own favorites" ON public.favorites AS permissive FOR DELETE TO authenticated USING ((( SELECT auth.uid() AS uid) = user_id));
CREATE POLICY "Users can view their own favorites" ON public.favorites AS permissive FOR SELECT TO authenticated USING ((( SELECT auth.uid() AS uid) = user_id));
CREATE POLICY "Kenza admins can review gender change requests" ON public.gender_change_requests AS permissive FOR UPDATE TO authenticated USING (is_kenza_admin()) WITH CHECK (is_kenza_admin());
CREATE POLICY "Members and admins can read gender change requests" ON public.gender_change_requests AS permissive FOR SELECT TO authenticated USING (((member_id = ( SELECT auth.uid() AS uid)) OR is_kenza_admin()));
CREATE POLICY "Members can submit own gender change requests" ON public.gender_change_requests AS permissive FOR INSERT TO authenticated WITH CHECK (((member_id = ( SELECT auth.uid() AS uid)) AND (status = 'pending'::text) AND (reviewed_by IS NULL) AND (reviewed_at IS NULL) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = ( SELECT auth.uid() AS uid)) AND (p.gender = gender_change_requests.current_gender) AND (p.gender IS NOT NULL))))));
CREATE POLICY "Public member profiles are readable by everyone" ON public.member_public_profiles AS permissive FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "Conversation participants can read messages" ON public.messages AS permissive FOR SELECT TO authenticated USING (((EXISTS ( SELECT 1
   FROM (conversations c
     JOIN products p ON (((p.id = c.product_id) AND (p.owner_id = c.seller_id))))
  WHERE ((c.id = messages.conversation_id) AND (c.seller_id = ( SELECT auth.uid() AS uid))))) OR (EXISTS ( SELECT 1
   FROM ((conversations c
     JOIN products p ON (((p.id = c.product_id) AND (p.owner_id = c.seller_id))))
     JOIN profiles buyer ON ((buyer.id = c.buyer_id)))
  WHERE ((c.id = messages.conversation_id) AND (c.buyer_id = ( SELECT auth.uid() AS uid)) AND ((p.audience = 'all'::text) OR ((p.audience = 'women_only'::text) AND (buyer.gender = 'female'::text)) OR ((p.audience = 'men_only'::text) AND (buyer.gender = 'male'::text))))))));
CREATE POLICY "Participants can send messages as themselves" ON public.messages AS permissive FOR INSERT TO authenticated WITH CHECK (((sender_id = ( SELECT auth.uid() AS uid)) AND ((EXISTS ( SELECT 1
   FROM (conversations c
     JOIN products p ON (((p.id = c.product_id) AND (p.owner_id = c.seller_id))))
  WHERE ((c.id = messages.conversation_id) AND (c.seller_id = ( SELECT auth.uid() AS uid))))) OR (EXISTS ( SELECT 1
   FROM ((conversations c
     JOIN products p ON (((p.id = c.product_id) AND (p.owner_id = c.seller_id))))
     JOIN profiles buyer ON ((buyer.id = c.buyer_id)))
  WHERE ((c.id = messages.conversation_id) AND (c.buyer_id = ( SELECT auth.uid() AS uid)) AND ((p.audience = 'all'::text) OR ((p.audience = 'women_only'::text) AND (buyer.gender = 'female'::text)) OR ((p.audience = 'men_only'::text) AND (buyer.gender = 'male'::text)))))))));
CREATE POLICY "Users can read own notifications" ON public.notifications AS permissive FOR SELECT TO authenticated USING ((( SELECT auth.uid() AS uid) = user_id));
CREATE POLICY "Users can update own notification read state" ON public.notifications AS permissive FOR UPDATE TO authenticated USING ((( SELECT auth.uid() AS uid) = user_id)) WITH CHECK ((( SELECT auth.uid() AS uid) = user_id));
CREATE POLICY "Users can read their own Pro Seller requests or admins can read" ON public.pro_seller_requests AS permissive FOR SELECT TO authenticated USING (((user_id = ( SELECT auth.uid() AS uid)) OR is_kenza_admin()));
CREATE POLICY "Members can add images to their own products" ON public.product_images AS permissive FOR INSERT TO authenticated WITH CHECK ((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_images.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid))))));
CREATE POLICY "Members can delete images of their own products" ON public.product_images AS permissive FOR DELETE TO authenticated USING ((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_images.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid))))));
CREATE POLICY "Members can update images of their own products" ON public.product_images AS permissive FOR UPDATE TO authenticated USING ((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_images.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid)))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_images.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid))))));
CREATE POLICY "Visitors and owners can read product images" ON public.product_images AS permissive FOR SELECT TO anon, authenticated USING ((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_images.product_id) AND ((p.status = 'published'::text) OR (p.owner_id = ( SELECT auth.uid() AS uid)))))));
CREATE POLICY "Buyer can withdraw pending offer" ON public.product_offers AS permissive FOR UPDATE TO authenticated USING (((( SELECT auth.uid() AS uid) = buyer_id) AND (status = 'pending'::text))) WITH CHECK (((( SELECT auth.uid() AS uid) = buyer_id) AND (status = 'withdrawn'::text)));
CREATE POLICY "Buyers can create offers for published products" ON public.product_offers AS permissive FOR INSERT TO authenticated WITH CHECK (((( SELECT auth.uid() AS uid) = buyer_id) AND (buyer_id <> seller_id) AND (EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_offers.product_id) AND (p.owner_id = product_offers.seller_id) AND (p.status = 'published'::text))))));
CREATE POLICY "Offer participants can read their offers" ON public.product_offers AS permissive FOR SELECT TO authenticated USING (((( SELECT auth.uid() AS uid) = buyer_id) OR (( SELECT auth.uid() AS uid) = seller_id)));
CREATE POLICY "Seller can respond to pending offer" ON public.product_offers AS permissive FOR UPDATE TO authenticated USING (((( SELECT auth.uid() AS uid) = seller_id) AND (status = 'pending'::text))) WITH CHECK (((( SELECT auth.uid() AS uid) = seller_id) AND (status = ANY (ARRAY['accepted'::text, 'rejected'::text]))));
CREATE POLICY "Buyer can cancel pending order" ON public.product_orders AS permissive FOR UPDATE TO authenticated USING (((( SELECT auth.uid() AS uid) = buyer_id) AND (status = 'pending'::text))) WITH CHECK (((( SELECT auth.uid() AS uid) = buyer_id) AND (status = 'cancelled'::text)));
CREATE POLICY "Buyer can complete delivered order" ON public.product_orders AS permissive FOR UPDATE TO authenticated USING (((( SELECT auth.uid() AS uid) = buyer_id) AND (status = 'delivered'::text))) WITH CHECK (((( SELECT auth.uid() AS uid) = buyer_id) AND (status = 'completed'::text)));
CREATE POLICY "Buyers can create orders for published products" ON public.product_orders AS permissive FOR INSERT TO authenticated WITH CHECK (((( SELECT auth.uid() AS uid) = buyer_id) AND (buyer_id <> seller_id) AND (EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_orders.product_id) AND (p.owner_id = product_orders.seller_id) AND (p.status = 'published'::text))))));
CREATE POLICY "Order participants can read their orders" ON public.product_orders AS permissive FOR SELECT TO authenticated USING (((( SELECT auth.uid() AS uid) = buyer_id) OR (( SELECT auth.uid() AS uid) = seller_id)));
CREATE POLICY "Seller can respond to pending or accepted order" ON public.product_orders AS permissive FOR UPDATE TO authenticated USING (((( SELECT auth.uid() AS uid) = seller_id) AND (status = ANY (ARRAY['pending'::text, 'accepted'::text])))) WITH CHECK (((( SELECT auth.uid() AS uid) = seller_id) AND (status = ANY (ARRAY['accepted'::text, 'rejected'::text, 'delivered'::text]))));
CREATE POLICY "pro seller owner deletes variants" ON public.product_variants AS permissive FOR DELETE TO authenticated USING (((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_variants.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid))))) AND (EXISTS ( SELECT 1
   FROM account_roles r
  WHERE ((r.user_id = ( SELECT auth.uid() AS uid)) AND (r.role = 'pro_seller'::text) AND r.is_active)))));
CREATE POLICY "pro seller owner inserts variants" ON public.product_variants AS permissive FOR INSERT TO authenticated WITH CHECK (((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_variants.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid))))) AND (EXISTS ( SELECT 1
   FROM account_roles r
  WHERE ((r.user_id = ( SELECT auth.uid() AS uid)) AND (r.role = 'pro_seller'::text) AND r.is_active)))));
CREATE POLICY "pro seller owner updates variants" ON public.product_variants AS permissive FOR UPDATE TO authenticated USING (((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_variants.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid))))) AND (EXISTS ( SELECT 1
   FROM account_roles r
  WHERE ((r.user_id = ( SELECT auth.uid() AS uid)) AND (r.role = 'pro_seller'::text) AND r.is_active))))) WITH CHECK (((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_variants.product_id) AND (p.owner_id = ( SELECT auth.uid() AS uid))))) AND (EXISTS ( SELECT 1
   FROM account_roles r
  WHERE ((r.user_id = ( SELECT auth.uid() AS uid)) AND (r.role = 'pro_seller'::text) AND r.is_active)))));
CREATE POLICY "read variants of visible products" ON public.product_variants AS permissive FOR SELECT TO anon, authenticated USING ((EXISTS ( SELECT 1
   FROM products p
  WHERE ((p.id = product_variants.product_id) AND ((p.status = 'published'::text) OR (p.owner_id = ( SELECT auth.uid() AS uid)))))));
CREATE POLICY "Members can create their own products" ON public.products AS permissive FOR INSERT TO authenticated WITH CHECK (((owner_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = ( SELECT auth.uid() AS uid)) AND (p.gender IS NOT NULL) AND ((products.audience = 'all'::text) OR ((products.audience = 'women_only'::text) AND (p.gender = 'female'::text)) OR ((products.audience = 'men_only'::text) AND (p.gender = 'male'::text))))))));
CREATE POLICY "Members can delete their own products" ON public.products AS permissive FOR DELETE TO authenticated USING ((( SELECT auth.uid() AS uid) = owner_id));
CREATE POLICY "Members can update their own products" ON public.products AS permissive FOR UPDATE TO authenticated USING ((owner_id = ( SELECT auth.uid() AS uid))) WITH CHECK (((owner_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = ( SELECT auth.uid() AS uid)) AND (p.gender IS NOT NULL) AND ((products.audience = 'all'::text) OR ((products.audience = 'women_only'::text) AND (p.gender = 'female'::text)) OR ((products.audience = 'men_only'::text) AND (p.gender = 'male'::text))))))));
CREATE POLICY "Visitors and owners can read products" ON public.products AS permissive FOR SELECT TO anon, authenticated USING (((owner_id = ( SELECT auth.uid() AS uid)) OR ((status = 'published'::text) AND ((audience = 'all'::text) OR ((( SELECT auth.uid() AS uid) IS NOT NULL) AND (EXISTS ( SELECT 1
   FROM profiles p
  WHERE ((p.id = ( SELECT auth.uid() AS uid)) AND (((products.audience = 'women_only'::text) AND (p.gender = 'female'::text)) OR ((products.audience = 'men_only'::text) AND (p.gender = 'male'::text)))))))))));
CREATE POLICY "Members can create their own profile" ON public.profiles AS permissive FOR INSERT TO authenticated WITH CHECK ((( SELECT auth.uid() AS uid) = id));
CREATE POLICY "Members can read their own profile" ON public.profiles AS permissive FOR SELECT TO authenticated USING ((( SELECT auth.uid() AS uid) = id));
CREATE POLICY "Members can update their own profile" ON public.profiles AS permissive FOR UPDATE TO authenticated USING ((id = ( SELECT auth.uid() AS uid))) WITH CHECK ((id = ( SELECT auth.uid() AS uid)));
CREATE POLICY "Active search synonyms are readable" ON public.search_synonyms AS permissive FOR SELECT TO anon, authenticated USING (is_active);
CREATE POLICY "Admins delete search synonyms" ON public.search_synonyms AS permissive FOR DELETE TO authenticated USING (is_kenza_admin());
CREATE POLICY "Admins insert search synonyms" ON public.search_synonyms AS permissive FOR INSERT TO authenticated WITH CHECK (is_kenza_admin());
CREATE POLICY "Admins update search synonyms" ON public.search_synonyms AS permissive FOR UPDATE TO authenticated USING (is_kenza_admin()) WITH CHECK (is_kenza_admin());
CREATE POLICY "Public can read confirmed-phone badge status" ON public.seller_phone_badge_status AS permissive FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "Members can publish their own public area" ON public.seller_public_locations AS permissive FOR INSERT TO authenticated WITH CHECK ((seller_id = ( SELECT auth.uid() AS uid)));
CREATE POLICY "Members can remove their own public area" ON public.seller_public_locations AS permissive FOR DELETE TO authenticated USING ((seller_id = ( SELECT auth.uid() AS uid)));
CREATE POLICY "Members can update their own public area" ON public.seller_public_locations AS permissive FOR UPDATE TO authenticated USING ((seller_id = ( SELECT auth.uid() AS uid))) WITH CHECK ((seller_id = ( SELECT auth.uid() AS uid)));
CREATE POLICY "Public can read voluntarily published seller areas" ON public.seller_public_locations AS permissive FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "Admins can moderate seller reviews" ON public.seller_reviews AS permissive FOR UPDATE TO authenticated USING (is_kenza_admin()) WITH CHECK (is_kenza_admin());
CREATE POLICY "Buyers can review their completed orders once" ON public.seller_reviews AS permissive FOR INSERT TO authenticated WITH CHECK (((buyer_id = ( SELECT auth.uid() AS uid)) AND (status = 'published'::text) AND (EXISTS ( SELECT 1
   FROM product_orders o
  WHERE ((o.id = seller_reviews.order_id) AND (o.buyer_id = ( SELECT auth.uid() AS uid)) AND (o.seller_id = seller_reviews.seller_id) AND (o.status = 'completed'::text))))));
CREATE POLICY "Public can read published seller reviews" ON public.seller_reviews AS permissive FOR SELECT TO anon, authenticated USING ((status = 'published'::text));
CREATE POLICY "Review participants and admins can read review records" ON public.seller_reviews AS permissive FOR SELECT TO authenticated USING (((buyer_id = ( SELECT auth.uid() AS uid)) OR (seller_id = ( SELECT auth.uid() AS uid)) OR is_kenza_admin()));
CREATE POLICY "Admins can review verification requests" ON public.seller_verifications AS permissive FOR UPDATE TO authenticated USING (is_kenza_admin()) WITH CHECK ((is_kenza_admin() AND (reviewed_by = ( SELECT auth.uid() AS uid)) AND (reviewed_at IS NOT NULL) AND (status = ANY (ARRAY['verified'::text, 'rejected'::text, 'revoked'::text]))));
CREATE POLICY "Members and admins can read verification requests" ON public.seller_verifications AS permissive FOR SELECT TO authenticated USING (((seller_id = ( SELECT auth.uid() AS uid)) OR is_kenza_admin()));
CREATE POLICY "Members can submit their own verification requests" ON public.seller_verifications AS permissive FOR INSERT TO authenticated WITH CHECK (((seller_id = ( SELECT auth.uid() AS uid)) AND (status = 'pending'::text) AND (reviewed_at IS NULL) AND (reviewed_by IS NULL)));
CREATE POLICY "Public can read verified seller badges" ON public.seller_verifications AS permissive FOR SELECT TO anon, authenticated USING ((status = 'verified'::text));
CREATE POLICY "Active stores are public and owners or admins can read all" ON public.stores AS permissive FOR SELECT TO anon, authenticated USING (((status = 'active'::text) OR (owner_id = ( SELECT auth.uid() AS uid)) OR is_kenza_admin()));
CREATE POLICY "Owners and admins can read all stores" ON public.stores AS permissive FOR SELECT TO authenticated USING (((owner_id = ( SELECT auth.uid() AS uid)) OR is_kenza_admin()));
CREATE POLICY "Owners can update their store profile" ON public.stores AS permissive FOR UPDATE TO authenticated USING (((owner_id = ( SELECT auth.uid() AS uid)) AND (is_kenza_admin() IS FALSE))) WITH CHECK (((owner_id = ( SELECT auth.uid() AS uid)) AND (is_kenza_admin() IS FALSE)));
CREATE POLICY "Public can read active stores" ON public.stores AS permissive FOR SELECT TO anon, authenticated USING ((status = 'active'::text));
CREATE POLICY "Members can delete their own avatar files" ON storage.objects AS permissive FOR DELETE TO authenticated USING (((bucket_id = 'member-avatars'::text) AND ((storage.foldername(name))[1] = ( SELECT (auth.uid())::text AS uid))));
CREATE POLICY "Members can update their own avatar files" ON storage.objects AS permissive FOR UPDATE TO authenticated USING (((bucket_id = 'member-avatars'::text) AND ((storage.foldername(name))[1] = ( SELECT (auth.uid())::text AS uid)))) WITH CHECK (((bucket_id = 'member-avatars'::text) AND ((storage.foldername(name))[1] = ( SELECT (auth.uid())::text AS uid))));
CREATE POLICY "Members can upload their own avatar files" ON storage.objects AS permissive FOR INSERT TO authenticated WITH CHECK (((bucket_id = 'member-avatars'::text) AND ((storage.foldername(name))[1] = ( SELECT (auth.uid())::text AS uid))));
CREATE POLICY "Store owners can delete their store media" ON storage.objects AS permissive FOR DELETE TO authenticated USING (((bucket_id = 'store-media'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text) AND (EXISTS ( SELECT 1
   FROM stores s
  WHERE (((s.id)::text = (storage.foldername(objects.name))[2]) AND (s.owner_id = ( SELECT auth.uid() AS uid)))))));
CREATE POLICY "Store owners can update their store media" ON storage.objects AS permissive FOR UPDATE TO authenticated USING (((bucket_id = 'store-media'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text) AND (EXISTS ( SELECT 1
   FROM stores s
  WHERE (((s.id)::text = (storage.foldername(objects.name))[2]) AND (s.owner_id = ( SELECT auth.uid() AS uid))))))) WITH CHECK (((bucket_id = 'store-media'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text) AND (EXISTS ( SELECT 1
   FROM stores s
  WHERE (((s.id)::text = (storage.foldername(objects.name))[2]) AND (s.owner_id = ( SELECT auth.uid() AS uid)))))));
CREATE POLICY "Store owners can upload their store media" ON storage.objects AS permissive FOR INSERT TO authenticated WITH CHECK (((bucket_id = 'store-media'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text) AND (EXISTS ( SELECT 1
   FROM stores s
  WHERE (((s.id)::text = (storage.foldername(objects.name))[2]) AND (s.owner_id = ( SELECT auth.uid() AS uid)))))));
CREATE POLICY "Store owners can view their store media metadata" ON storage.objects AS permissive FOR SELECT TO authenticated USING (((bucket_id = 'store-media'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text) AND (EXISTS ( SELECT 1
   FROM stores s
  WHERE (((s.id)::text = (storage.foldername(objects.name))[2]) AND (s.owner_id = ( SELECT auth.uid() AS uid)))))));
CREATE POLICY product_images_delete_own_product ON storage.objects AS permissive FOR DELETE TO authenticated USING (((bucket_id = 'product-images'::text) AND (owner_id = ( SELECT (auth.uid())::text AS uid)) AND ((storage.foldername(name))[1] = ( SELECT (auth.uid())::text AS uid))));
CREATE POLICY product_images_insert_own_product ON storage.objects AS permissive FOR INSERT TO authenticated WITH CHECK (((bucket_id = 'product-images'::text) AND ((storage.foldername(name))[1] = ( SELECT (auth.uid())::text AS uid)) AND (EXISTS ( SELECT 1
   FROM products p
  WHERE (((p.id)::text = (storage.foldername(objects.name))[2]) AND (p.owner_id = ( SELECT auth.uid() AS uid)))))));
CREATE POLICY product_images_select_published_or_owner ON storage.objects AS permissive FOR SELECT TO anon, authenticated USING (((bucket_id = 'product-images'::text) AND ((((storage.foldername(name))[1] = ( SELECT (auth.uid())::text AS uid)) AND (( SELECT auth.uid() AS uid) IS NOT NULL)) OR (EXISTS ( SELECT 1
   FROM (product_images pi
     JOIN products p ON ((p.id = pi.product_id)))
  WHERE ((pi.storage_path = objects.name) AND (p.status = 'published'::text)))))));
CREATE POLICY product_images_update_own_product ON storage.objects AS permissive FOR UPDATE TO authenticated USING (((bucket_id = 'product-images'::text) AND (owner_id = ( SELECT (auth.uid())::text AS uid)) AND ((storage.foldername(name))[1] = ( SELECT (auth.uid())::text AS uid)))) WITH CHECK (((bucket_id = 'product-images'::text) AND (owner_id = ( SELECT (auth.uid())::text AS uid)) AND ((storage.foldername(name))[1] = ( SELECT (auth.uid())::text AS uid)) AND (EXISTS ( SELECT 1
   FROM products p
  WHERE (((p.id)::text = (storage.foldername(objects.name))[2]) AND (p.owner_id = ( SELECT auth.uid() AS uid)))))));

-- RLS ENABLEMENT
ALTER TABLE public.account_roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.admin_accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_model_pricing ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_usage_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_usage_limits ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_usage_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.device_tokens ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.favorites ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gender_change_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.member_public_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pro_seller_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_images ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_moderation ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_offers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_variants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.push_notification_deliveries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.search_synonyms ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.seller_phone_badge_status ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.seller_public_locations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.seller_reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.seller_verifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.stores ENABLE ROW LEVEL SECURITY;

-- TABLE GRANTS: PUBLIC AND STORAGE
GRANT SELECT ON TABLE public.account_roles TO authenticated;
GRANT DELETE ON TABLE public.account_roles TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.account_roles TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.account_roles TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.account_roles TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.account_roles TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.account_roles TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.account_roles TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.account_roles TO service_role;
GRANT INSERT ON TABLE public.account_roles TO service_role;
GRANT REFERENCES ON TABLE public.account_roles TO service_role;
GRANT SELECT ON TABLE public.account_roles TO service_role;
GRANT TRIGGER ON TABLE public.account_roles TO service_role;
GRANT TRUNCATE ON TABLE public.account_roles TO service_role;
GRANT UPDATE ON TABLE public.account_roles TO service_role;
GRANT SELECT ON TABLE public.admin_accounts TO authenticated;
GRANT DELETE ON TABLE public.admin_accounts TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.admin_accounts TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.admin_accounts TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.admin_accounts TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.admin_accounts TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.admin_accounts TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.admin_accounts TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.admin_accounts TO service_role;
GRANT INSERT ON TABLE public.admin_accounts TO service_role;
GRANT REFERENCES ON TABLE public.admin_accounts TO service_role;
GRANT SELECT ON TABLE public.admin_accounts TO service_role;
GRANT TRIGGER ON TABLE public.admin_accounts TO service_role;
GRANT TRUNCATE ON TABLE public.admin_accounts TO service_role;
GRANT UPDATE ON TABLE public.admin_accounts TO service_role;
GRANT SELECT ON TABLE public.ai_model_pricing TO authenticated;
GRANT UPDATE ON TABLE public.ai_model_pricing TO authenticated;
GRANT DELETE ON TABLE public.ai_model_pricing TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.ai_model_pricing TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.ai_model_pricing TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.ai_model_pricing TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.ai_model_pricing TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.ai_model_pricing TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.ai_model_pricing TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.ai_model_pricing TO service_role;
GRANT INSERT ON TABLE public.ai_model_pricing TO service_role;
GRANT REFERENCES ON TABLE public.ai_model_pricing TO service_role;
GRANT SELECT ON TABLE public.ai_model_pricing TO service_role;
GRANT TRIGGER ON TABLE public.ai_model_pricing TO service_role;
GRANT TRUNCATE ON TABLE public.ai_model_pricing TO service_role;
GRANT UPDATE ON TABLE public.ai_model_pricing TO service_role;
GRANT DELETE ON TABLE public.ai_usage_daily_summary TO anon;
GRANT INSERT ON TABLE public.ai_usage_daily_summary TO anon;
GRANT REFERENCES ON TABLE public.ai_usage_daily_summary TO anon;
GRANT SELECT ON TABLE public.ai_usage_daily_summary TO anon;
GRANT TRIGGER ON TABLE public.ai_usage_daily_summary TO anon;
GRANT TRUNCATE ON TABLE public.ai_usage_daily_summary TO anon;
GRANT UPDATE ON TABLE public.ai_usage_daily_summary TO anon;
GRANT DELETE ON TABLE public.ai_usage_daily_summary TO authenticated;
GRANT INSERT ON TABLE public.ai_usage_daily_summary TO authenticated;
GRANT REFERENCES ON TABLE public.ai_usage_daily_summary TO authenticated;
GRANT SELECT ON TABLE public.ai_usage_daily_summary TO authenticated;
GRANT TRIGGER ON TABLE public.ai_usage_daily_summary TO authenticated;
GRANT TRUNCATE ON TABLE public.ai_usage_daily_summary TO authenticated;
GRANT UPDATE ON TABLE public.ai_usage_daily_summary TO authenticated;
GRANT DELETE ON TABLE public.ai_usage_daily_summary TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.ai_usage_daily_summary TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.ai_usage_daily_summary TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.ai_usage_daily_summary TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.ai_usage_daily_summary TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.ai_usage_daily_summary TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.ai_usage_daily_summary TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.ai_usage_daily_summary TO service_role;
GRANT INSERT ON TABLE public.ai_usage_daily_summary TO service_role;
GRANT REFERENCES ON TABLE public.ai_usage_daily_summary TO service_role;
GRANT SELECT ON TABLE public.ai_usage_daily_summary TO service_role;
GRANT TRIGGER ON TABLE public.ai_usage_daily_summary TO service_role;
GRANT TRUNCATE ON TABLE public.ai_usage_daily_summary TO service_role;
GRANT UPDATE ON TABLE public.ai_usage_daily_summary TO service_role;
GRANT SELECT ON TABLE public.ai_usage_events TO authenticated;
GRANT DELETE ON TABLE public.ai_usage_events TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.ai_usage_events TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.ai_usage_events TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.ai_usage_events TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.ai_usage_events TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.ai_usage_events TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.ai_usage_events TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.ai_usage_events TO service_role;
GRANT INSERT ON TABLE public.ai_usage_events TO service_role;
GRANT REFERENCES ON TABLE public.ai_usage_events TO service_role;
GRANT SELECT ON TABLE public.ai_usage_events TO service_role;
GRANT TRIGGER ON TABLE public.ai_usage_events TO service_role;
GRANT TRUNCATE ON TABLE public.ai_usage_events TO service_role;
GRANT UPDATE ON TABLE public.ai_usage_events TO service_role;
GRANT SELECT ON TABLE public.ai_usage_limits TO authenticated;
GRANT UPDATE ON TABLE public.ai_usage_limits TO authenticated;
GRANT DELETE ON TABLE public.ai_usage_limits TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.ai_usage_limits TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.ai_usage_limits TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.ai_usage_limits TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.ai_usage_limits TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.ai_usage_limits TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.ai_usage_limits TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.ai_usage_limits TO service_role;
GRANT INSERT ON TABLE public.ai_usage_limits TO service_role;
GRANT REFERENCES ON TABLE public.ai_usage_limits TO service_role;
GRANT SELECT ON TABLE public.ai_usage_limits TO service_role;
GRANT TRIGGER ON TABLE public.ai_usage_limits TO service_role;
GRANT TRUNCATE ON TABLE public.ai_usage_limits TO service_role;
GRANT UPDATE ON TABLE public.ai_usage_limits TO service_role;
GRANT DELETE ON TABLE public.ai_usage_monthly_overview TO anon;
GRANT INSERT ON TABLE public.ai_usage_monthly_overview TO anon;
GRANT REFERENCES ON TABLE public.ai_usage_monthly_overview TO anon;
GRANT SELECT ON TABLE public.ai_usage_monthly_overview TO anon;
GRANT TRIGGER ON TABLE public.ai_usage_monthly_overview TO anon;
GRANT TRUNCATE ON TABLE public.ai_usage_monthly_overview TO anon;
GRANT UPDATE ON TABLE public.ai_usage_monthly_overview TO anon;
GRANT DELETE ON TABLE public.ai_usage_monthly_overview TO authenticated;
GRANT INSERT ON TABLE public.ai_usage_monthly_overview TO authenticated;
GRANT REFERENCES ON TABLE public.ai_usage_monthly_overview TO authenticated;
GRANT SELECT ON TABLE public.ai_usage_monthly_overview TO authenticated;
GRANT TRIGGER ON TABLE public.ai_usage_monthly_overview TO authenticated;
GRANT TRUNCATE ON TABLE public.ai_usage_monthly_overview TO authenticated;
GRANT UPDATE ON TABLE public.ai_usage_monthly_overview TO authenticated;
GRANT DELETE ON TABLE public.ai_usage_monthly_overview TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.ai_usage_monthly_overview TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.ai_usage_monthly_overview TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.ai_usage_monthly_overview TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.ai_usage_monthly_overview TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.ai_usage_monthly_overview TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.ai_usage_monthly_overview TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.ai_usage_monthly_overview TO service_role;
GRANT INSERT ON TABLE public.ai_usage_monthly_overview TO service_role;
GRANT REFERENCES ON TABLE public.ai_usage_monthly_overview TO service_role;
GRANT SELECT ON TABLE public.ai_usage_monthly_overview TO service_role;
GRANT TRIGGER ON TABLE public.ai_usage_monthly_overview TO service_role;
GRANT TRUNCATE ON TABLE public.ai_usage_monthly_overview TO service_role;
GRANT UPDATE ON TABLE public.ai_usage_monthly_overview TO service_role;
GRANT SELECT ON TABLE public.ai_usage_settings TO authenticated;
GRANT UPDATE ON TABLE public.ai_usage_settings TO authenticated;
GRANT DELETE ON TABLE public.ai_usage_settings TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.ai_usage_settings TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.ai_usage_settings TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.ai_usage_settings TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.ai_usage_settings TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.ai_usage_settings TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.ai_usage_settings TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.ai_usage_settings TO service_role;
GRANT INSERT ON TABLE public.ai_usage_settings TO service_role;
GRANT REFERENCES ON TABLE public.ai_usage_settings TO service_role;
GRANT SELECT ON TABLE public.ai_usage_settings TO service_role;
GRANT TRIGGER ON TABLE public.ai_usage_settings TO service_role;
GRANT TRUNCATE ON TABLE public.ai_usage_settings TO service_role;
GRANT UPDATE ON TABLE public.ai_usage_settings TO service_role;
GRANT SELECT ON TABLE public.categories TO anon;
GRANT SELECT ON TABLE public.categories TO authenticated;
GRANT DELETE ON TABLE public.categories TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.categories TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.categories TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.categories TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.categories TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.categories TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.categories TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.categories TO service_role;
GRANT INSERT ON TABLE public.categories TO service_role;
GRANT REFERENCES ON TABLE public.categories TO service_role;
GRANT SELECT ON TABLE public.categories TO service_role;
GRANT TRIGGER ON TABLE public.categories TO service_role;
GRANT TRUNCATE ON TABLE public.categories TO service_role;
GRANT UPDATE ON TABLE public.categories TO service_role;
GRANT DELETE ON TABLE public.conversations TO authenticated;
GRANT INSERT ON TABLE public.conversations TO authenticated;
GRANT REFERENCES ON TABLE public.conversations TO authenticated;
GRANT SELECT ON TABLE public.conversations TO authenticated;
GRANT TRIGGER ON TABLE public.conversations TO authenticated;
GRANT TRUNCATE ON TABLE public.conversations TO authenticated;
GRANT UPDATE ON TABLE public.conversations TO authenticated;
GRANT DELETE ON TABLE public.conversations TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.conversations TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.conversations TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.conversations TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.conversations TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.conversations TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.conversations TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.conversations TO service_role;
GRANT INSERT ON TABLE public.conversations TO service_role;
GRANT REFERENCES ON TABLE public.conversations TO service_role;
GRANT SELECT ON TABLE public.conversations TO service_role;
GRANT TRIGGER ON TABLE public.conversations TO service_role;
GRANT TRUNCATE ON TABLE public.conversations TO service_role;
GRANT UPDATE ON TABLE public.conversations TO service_role;
GRANT DELETE ON TABLE public.device_tokens TO authenticated;
GRANT INSERT ON TABLE public.device_tokens TO authenticated;
GRANT SELECT ON TABLE public.device_tokens TO authenticated;
GRANT UPDATE ON TABLE public.device_tokens TO authenticated;
GRANT DELETE ON TABLE public.device_tokens TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.device_tokens TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.device_tokens TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.device_tokens TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.device_tokens TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.device_tokens TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.device_tokens TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.device_tokens TO service_role;
GRANT INSERT ON TABLE public.device_tokens TO service_role;
GRANT REFERENCES ON TABLE public.device_tokens TO service_role;
GRANT SELECT ON TABLE public.device_tokens TO service_role;
GRANT TRIGGER ON TABLE public.device_tokens TO service_role;
GRANT TRUNCATE ON TABLE public.device_tokens TO service_role;
GRANT UPDATE ON TABLE public.device_tokens TO service_role;
GRANT DELETE ON TABLE public.favorites TO authenticated;
GRANT INSERT ON TABLE public.favorites TO authenticated;
GRANT REFERENCES ON TABLE public.favorites TO authenticated;
GRANT SELECT ON TABLE public.favorites TO authenticated;
GRANT TRIGGER ON TABLE public.favorites TO authenticated;
GRANT TRUNCATE ON TABLE public.favorites TO authenticated;
GRANT UPDATE ON TABLE public.favorites TO authenticated;
GRANT DELETE ON TABLE public.favorites TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.favorites TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.favorites TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.favorites TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.favorites TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.favorites TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.favorites TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.favorites TO service_role;
GRANT INSERT ON TABLE public.favorites TO service_role;
GRANT REFERENCES ON TABLE public.favorites TO service_role;
GRANT SELECT ON TABLE public.favorites TO service_role;
GRANT TRIGGER ON TABLE public.favorites TO service_role;
GRANT TRUNCATE ON TABLE public.favorites TO service_role;
GRANT UPDATE ON TABLE public.favorites TO service_role;
GRANT DELETE ON TABLE public.gender_change_requests TO anon;
GRANT INSERT ON TABLE public.gender_change_requests TO anon;
GRANT REFERENCES ON TABLE public.gender_change_requests TO anon;
GRANT SELECT ON TABLE public.gender_change_requests TO anon;
GRANT TRIGGER ON TABLE public.gender_change_requests TO anon;
GRANT TRUNCATE ON TABLE public.gender_change_requests TO anon;
GRANT UPDATE ON TABLE public.gender_change_requests TO anon;
GRANT DELETE ON TABLE public.gender_change_requests TO authenticated;
GRANT INSERT ON TABLE public.gender_change_requests TO authenticated;
GRANT REFERENCES ON TABLE public.gender_change_requests TO authenticated;
GRANT SELECT ON TABLE public.gender_change_requests TO authenticated;
GRANT TRIGGER ON TABLE public.gender_change_requests TO authenticated;
GRANT TRUNCATE ON TABLE public.gender_change_requests TO authenticated;
GRANT UPDATE ON TABLE public.gender_change_requests TO authenticated;
GRANT DELETE ON TABLE public.gender_change_requests TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.gender_change_requests TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.gender_change_requests TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.gender_change_requests TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.gender_change_requests TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.gender_change_requests TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.gender_change_requests TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.gender_change_requests TO service_role;
GRANT INSERT ON TABLE public.gender_change_requests TO service_role;
GRANT REFERENCES ON TABLE public.gender_change_requests TO service_role;
GRANT SELECT ON TABLE public.gender_change_requests TO service_role;
GRANT TRIGGER ON TABLE public.gender_change_requests TO service_role;
GRANT TRUNCATE ON TABLE public.gender_change_requests TO service_role;
GRANT UPDATE ON TABLE public.gender_change_requests TO service_role;
GRANT SELECT ON TABLE public.member_public_profiles TO anon;
GRANT SELECT ON TABLE public.member_public_profiles TO authenticated;
GRANT DELETE ON TABLE public.member_public_profiles TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.member_public_profiles TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.member_public_profiles TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.member_public_profiles TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.member_public_profiles TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.member_public_profiles TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.member_public_profiles TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.member_public_profiles TO service_role;
GRANT INSERT ON TABLE public.member_public_profiles TO service_role;
GRANT REFERENCES ON TABLE public.member_public_profiles TO service_role;
GRANT SELECT ON TABLE public.member_public_profiles TO service_role;
GRANT TRIGGER ON TABLE public.member_public_profiles TO service_role;
GRANT TRUNCATE ON TABLE public.member_public_profiles TO service_role;
GRANT UPDATE ON TABLE public.member_public_profiles TO service_role;
GRANT DELETE ON TABLE public.messages TO authenticated;
GRANT INSERT ON TABLE public.messages TO authenticated;
GRANT REFERENCES ON TABLE public.messages TO authenticated;
GRANT SELECT ON TABLE public.messages TO authenticated;
GRANT TRIGGER ON TABLE public.messages TO authenticated;
GRANT TRUNCATE ON TABLE public.messages TO authenticated;
GRANT UPDATE ON TABLE public.messages TO authenticated;
GRANT DELETE ON TABLE public.messages TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.messages TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.messages TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.messages TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.messages TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.messages TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.messages TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.messages TO service_role;
GRANT INSERT ON TABLE public.messages TO service_role;
GRANT REFERENCES ON TABLE public.messages TO service_role;
GRANT SELECT ON TABLE public.messages TO service_role;
GRANT TRIGGER ON TABLE public.messages TO service_role;
GRANT TRUNCATE ON TABLE public.messages TO service_role;
GRANT UPDATE ON TABLE public.messages TO service_role;
GRANT DELETE ON TABLE public.notifications TO authenticated;
GRANT INSERT ON TABLE public.notifications TO authenticated;
GRANT REFERENCES ON TABLE public.notifications TO authenticated;
GRANT SELECT ON TABLE public.notifications TO authenticated;
GRANT TRIGGER ON TABLE public.notifications TO authenticated;
GRANT TRUNCATE ON TABLE public.notifications TO authenticated;
GRANT UPDATE ON TABLE public.notifications TO authenticated;
GRANT DELETE ON TABLE public.notifications TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.notifications TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.notifications TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.notifications TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.notifications TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.notifications TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.notifications TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.notifications TO service_role;
GRANT INSERT ON TABLE public.notifications TO service_role;
GRANT REFERENCES ON TABLE public.notifications TO service_role;
GRANT SELECT ON TABLE public.notifications TO service_role;
GRANT TRIGGER ON TABLE public.notifications TO service_role;
GRANT TRUNCATE ON TABLE public.notifications TO service_role;
GRANT UPDATE ON TABLE public.notifications TO service_role;
GRANT SELECT ON TABLE public.pro_seller_requests TO authenticated;
GRANT DELETE ON TABLE public.pro_seller_requests TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.pro_seller_requests TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.pro_seller_requests TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.pro_seller_requests TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.pro_seller_requests TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.pro_seller_requests TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.pro_seller_requests TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.pro_seller_requests TO service_role;
GRANT INSERT ON TABLE public.pro_seller_requests TO service_role;
GRANT REFERENCES ON TABLE public.pro_seller_requests TO service_role;
GRANT SELECT ON TABLE public.pro_seller_requests TO service_role;
GRANT TRIGGER ON TABLE public.pro_seller_requests TO service_role;
GRANT TRUNCATE ON TABLE public.pro_seller_requests TO service_role;
GRANT UPDATE ON TABLE public.pro_seller_requests TO service_role;
GRANT SELECT ON TABLE public.product_images TO anon;
GRANT DELETE ON TABLE public.product_images TO authenticated;
GRANT INSERT ON TABLE public.product_images TO authenticated;
GRANT SELECT ON TABLE public.product_images TO authenticated;
GRANT UPDATE ON TABLE public.product_images TO authenticated;
GRANT DELETE ON TABLE public.product_images TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.product_images TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.product_images TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.product_images TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.product_images TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.product_images TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.product_images TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.product_images TO service_role;
GRANT INSERT ON TABLE public.product_images TO service_role;
GRANT REFERENCES ON TABLE public.product_images TO service_role;
GRANT SELECT ON TABLE public.product_images TO service_role;
GRANT TRIGGER ON TABLE public.product_images TO service_role;
GRANT TRUNCATE ON TABLE public.product_images TO service_role;
GRANT UPDATE ON TABLE public.product_images TO service_role;
GRANT DELETE ON TABLE public.product_moderation TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.product_moderation TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.product_moderation TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.product_moderation TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.product_moderation TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.product_moderation TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.product_moderation TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.product_moderation TO service_role;
GRANT INSERT ON TABLE public.product_moderation TO service_role;
GRANT REFERENCES ON TABLE public.product_moderation TO service_role;
GRANT SELECT ON TABLE public.product_moderation TO service_role;
GRANT TRIGGER ON TABLE public.product_moderation TO service_role;
GRANT TRUNCATE ON TABLE public.product_moderation TO service_role;
GRANT UPDATE ON TABLE public.product_moderation TO service_role;
GRANT INSERT ON TABLE public.product_offers TO authenticated;
GRANT REFERENCES ON TABLE public.product_offers TO authenticated;
GRANT SELECT ON TABLE public.product_offers TO authenticated;
GRANT TRIGGER ON TABLE public.product_offers TO authenticated;
GRANT DELETE ON TABLE public.product_offers TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.product_offers TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.product_offers TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.product_offers TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.product_offers TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.product_offers TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.product_offers TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.product_offers TO service_role;
GRANT INSERT ON TABLE public.product_offers TO service_role;
GRANT REFERENCES ON TABLE public.product_offers TO service_role;
GRANT SELECT ON TABLE public.product_offers TO service_role;
GRANT TRIGGER ON TABLE public.product_offers TO service_role;
GRANT TRUNCATE ON TABLE public.product_offers TO service_role;
GRANT UPDATE ON TABLE public.product_offers TO service_role;
GRANT INSERT ON TABLE public.product_orders TO authenticated;
GRANT REFERENCES ON TABLE public.product_orders TO authenticated;
GRANT SELECT ON TABLE public.product_orders TO authenticated;
GRANT TRIGGER ON TABLE public.product_orders TO authenticated;
GRANT DELETE ON TABLE public.product_orders TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.product_orders TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.product_orders TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.product_orders TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.product_orders TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.product_orders TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.product_orders TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.product_orders TO service_role;
GRANT INSERT ON TABLE public.product_orders TO service_role;
GRANT REFERENCES ON TABLE public.product_orders TO service_role;
GRANT SELECT ON TABLE public.product_orders TO service_role;
GRANT TRIGGER ON TABLE public.product_orders TO service_role;
GRANT TRUNCATE ON TABLE public.product_orders TO service_role;
GRANT UPDATE ON TABLE public.product_orders TO service_role;
GRANT REFERENCES ON TABLE public.product_variants TO anon;
GRANT SELECT ON TABLE public.product_variants TO anon;
GRANT TRIGGER ON TABLE public.product_variants TO anon;
GRANT DELETE ON TABLE public.product_variants TO authenticated;
GRANT INSERT ON TABLE public.product_variants TO authenticated;
GRANT REFERENCES ON TABLE public.product_variants TO authenticated;
GRANT SELECT ON TABLE public.product_variants TO authenticated;
GRANT TRIGGER ON TABLE public.product_variants TO authenticated;
GRANT UPDATE ON TABLE public.product_variants TO authenticated;
GRANT DELETE ON TABLE public.product_variants TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.product_variants TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.product_variants TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.product_variants TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.product_variants TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.product_variants TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.product_variants TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.product_variants TO service_role;
GRANT INSERT ON TABLE public.product_variants TO service_role;
GRANT REFERENCES ON TABLE public.product_variants TO service_role;
GRANT SELECT ON TABLE public.product_variants TO service_role;
GRANT TRIGGER ON TABLE public.product_variants TO service_role;
GRANT TRUNCATE ON TABLE public.product_variants TO service_role;
GRANT UPDATE ON TABLE public.product_variants TO service_role;
GRANT SELECT ON TABLE public.products TO anon;
GRANT DELETE ON TABLE public.products TO authenticated;
GRANT INSERT ON TABLE public.products TO authenticated;
GRANT SELECT ON TABLE public.products TO authenticated;
GRANT DELETE ON TABLE public.products TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.products TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.products TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.products TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.products TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.products TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.products TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.products TO service_role;
GRANT INSERT ON TABLE public.products TO service_role;
GRANT REFERENCES ON TABLE public.products TO service_role;
GRANT SELECT ON TABLE public.products TO service_role;
GRANT TRIGGER ON TABLE public.products TO service_role;
GRANT TRUNCATE ON TABLE public.products TO service_role;
GRANT UPDATE ON TABLE public.products TO service_role;
GRANT SELECT ON TABLE public.profiles TO anon;
GRANT INSERT ON TABLE public.profiles TO authenticated;
GRANT SELECT ON TABLE public.profiles TO authenticated;
GRANT UPDATE ON TABLE public.profiles TO authenticated;
GRANT DELETE ON TABLE public.profiles TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.profiles TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.profiles TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.profiles TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.profiles TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.profiles TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.profiles TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.profiles TO service_role;
GRANT INSERT ON TABLE public.profiles TO service_role;
GRANT REFERENCES ON TABLE public.profiles TO service_role;
GRANT SELECT ON TABLE public.profiles TO service_role;
GRANT TRIGGER ON TABLE public.profiles TO service_role;
GRANT TRUNCATE ON TABLE public.profiles TO service_role;
GRANT UPDATE ON TABLE public.profiles TO service_role;
GRANT DELETE ON TABLE public.push_notification_deliveries TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.push_notification_deliveries TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.push_notification_deliveries TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.push_notification_deliveries TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.push_notification_deliveries TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.push_notification_deliveries TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.push_notification_deliveries TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.push_notification_deliveries TO service_role;
GRANT INSERT ON TABLE public.push_notification_deliveries TO service_role;
GRANT REFERENCES ON TABLE public.push_notification_deliveries TO service_role;
GRANT SELECT ON TABLE public.push_notification_deliveries TO service_role;
GRANT TRIGGER ON TABLE public.push_notification_deliveries TO service_role;
GRANT TRUNCATE ON TABLE public.push_notification_deliveries TO service_role;
GRANT UPDATE ON TABLE public.push_notification_deliveries TO service_role;
GRANT DELETE ON TABLE public.search_synonyms TO anon;
GRANT INSERT ON TABLE public.search_synonyms TO anon;
GRANT REFERENCES ON TABLE public.search_synonyms TO anon;
GRANT SELECT ON TABLE public.search_synonyms TO anon;
GRANT TRIGGER ON TABLE public.search_synonyms TO anon;
GRANT TRUNCATE ON TABLE public.search_synonyms TO anon;
GRANT UPDATE ON TABLE public.search_synonyms TO anon;
GRANT DELETE ON TABLE public.search_synonyms TO authenticated;
GRANT INSERT ON TABLE public.search_synonyms TO authenticated;
GRANT REFERENCES ON TABLE public.search_synonyms TO authenticated;
GRANT SELECT ON TABLE public.search_synonyms TO authenticated;
GRANT TRIGGER ON TABLE public.search_synonyms TO authenticated;
GRANT TRUNCATE ON TABLE public.search_synonyms TO authenticated;
GRANT UPDATE ON TABLE public.search_synonyms TO authenticated;
GRANT DELETE ON TABLE public.search_synonyms TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.search_synonyms TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.search_synonyms TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.search_synonyms TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.search_synonyms TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.search_synonyms TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.search_synonyms TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.search_synonyms TO service_role;
GRANT INSERT ON TABLE public.search_synonyms TO service_role;
GRANT REFERENCES ON TABLE public.search_synonyms TO service_role;
GRANT SELECT ON TABLE public.search_synonyms TO service_role;
GRANT TRIGGER ON TABLE public.search_synonyms TO service_role;
GRANT TRUNCATE ON TABLE public.search_synonyms TO service_role;
GRANT UPDATE ON TABLE public.search_synonyms TO service_role;
GRANT SELECT ON TABLE public.seller_phone_badge_status TO anon;
GRANT SELECT ON TABLE public.seller_phone_badge_status TO authenticated;
GRANT DELETE ON TABLE public.seller_phone_badge_status TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.seller_phone_badge_status TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.seller_phone_badge_status TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.seller_phone_badge_status TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.seller_phone_badge_status TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.seller_phone_badge_status TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.seller_phone_badge_status TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.seller_phone_badge_status TO service_role;
GRANT INSERT ON TABLE public.seller_phone_badge_status TO service_role;
GRANT REFERENCES ON TABLE public.seller_phone_badge_status TO service_role;
GRANT SELECT ON TABLE public.seller_phone_badge_status TO service_role;
GRANT TRIGGER ON TABLE public.seller_phone_badge_status TO service_role;
GRANT TRUNCATE ON TABLE public.seller_phone_badge_status TO service_role;
GRANT UPDATE ON TABLE public.seller_phone_badge_status TO service_role;
GRANT DELETE ON TABLE public.seller_public_badges TO anon;
GRANT INSERT ON TABLE public.seller_public_badges TO anon;
GRANT REFERENCES ON TABLE public.seller_public_badges TO anon;
GRANT SELECT ON TABLE public.seller_public_badges TO anon;
GRANT TRIGGER ON TABLE public.seller_public_badges TO anon;
GRANT TRUNCATE ON TABLE public.seller_public_badges TO anon;
GRANT UPDATE ON TABLE public.seller_public_badges TO anon;
GRANT DELETE ON TABLE public.seller_public_badges TO authenticated;
GRANT INSERT ON TABLE public.seller_public_badges TO authenticated;
GRANT REFERENCES ON TABLE public.seller_public_badges TO authenticated;
GRANT SELECT ON TABLE public.seller_public_badges TO authenticated;
GRANT TRIGGER ON TABLE public.seller_public_badges TO authenticated;
GRANT TRUNCATE ON TABLE public.seller_public_badges TO authenticated;
GRANT UPDATE ON TABLE public.seller_public_badges TO authenticated;
GRANT DELETE ON TABLE public.seller_public_badges TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.seller_public_badges TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.seller_public_badges TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.seller_public_badges TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.seller_public_badges TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.seller_public_badges TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.seller_public_badges TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.seller_public_badges TO service_role;
GRANT INSERT ON TABLE public.seller_public_badges TO service_role;
GRANT REFERENCES ON TABLE public.seller_public_badges TO service_role;
GRANT SELECT ON TABLE public.seller_public_badges TO service_role;
GRANT TRIGGER ON TABLE public.seller_public_badges TO service_role;
GRANT TRUNCATE ON TABLE public.seller_public_badges TO service_role;
GRANT UPDATE ON TABLE public.seller_public_badges TO service_role;
GRANT SELECT ON TABLE public.seller_public_locations TO anon;
GRANT DELETE ON TABLE public.seller_public_locations TO authenticated;
GRANT INSERT ON TABLE public.seller_public_locations TO authenticated;
GRANT SELECT ON TABLE public.seller_public_locations TO authenticated;
GRANT UPDATE ON TABLE public.seller_public_locations TO authenticated;
GRANT DELETE ON TABLE public.seller_public_locations TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.seller_public_locations TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.seller_public_locations TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.seller_public_locations TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.seller_public_locations TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.seller_public_locations TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.seller_public_locations TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.seller_public_locations TO service_role;
GRANT INSERT ON TABLE public.seller_public_locations TO service_role;
GRANT REFERENCES ON TABLE public.seller_public_locations TO service_role;
GRANT SELECT ON TABLE public.seller_public_locations TO service_role;
GRANT TRIGGER ON TABLE public.seller_public_locations TO service_role;
GRANT TRUNCATE ON TABLE public.seller_public_locations TO service_role;
GRANT UPDATE ON TABLE public.seller_public_locations TO service_role;
GRANT DELETE ON TABLE public.seller_public_reviews TO anon;
GRANT INSERT ON TABLE public.seller_public_reviews TO anon;
GRANT REFERENCES ON TABLE public.seller_public_reviews TO anon;
GRANT SELECT ON TABLE public.seller_public_reviews TO anon;
GRANT TRIGGER ON TABLE public.seller_public_reviews TO anon;
GRANT TRUNCATE ON TABLE public.seller_public_reviews TO anon;
GRANT UPDATE ON TABLE public.seller_public_reviews TO anon;
GRANT DELETE ON TABLE public.seller_public_reviews TO authenticated;
GRANT INSERT ON TABLE public.seller_public_reviews TO authenticated;
GRANT REFERENCES ON TABLE public.seller_public_reviews TO authenticated;
GRANT SELECT ON TABLE public.seller_public_reviews TO authenticated;
GRANT TRIGGER ON TABLE public.seller_public_reviews TO authenticated;
GRANT TRUNCATE ON TABLE public.seller_public_reviews TO authenticated;
GRANT UPDATE ON TABLE public.seller_public_reviews TO authenticated;
GRANT DELETE ON TABLE public.seller_public_reviews TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.seller_public_reviews TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.seller_public_reviews TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.seller_public_reviews TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.seller_public_reviews TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.seller_public_reviews TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.seller_public_reviews TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.seller_public_reviews TO service_role;
GRANT INSERT ON TABLE public.seller_public_reviews TO service_role;
GRANT REFERENCES ON TABLE public.seller_public_reviews TO service_role;
GRANT SELECT ON TABLE public.seller_public_reviews TO service_role;
GRANT TRIGGER ON TABLE public.seller_public_reviews TO service_role;
GRANT TRUNCATE ON TABLE public.seller_public_reviews TO service_role;
GRANT UPDATE ON TABLE public.seller_public_reviews TO service_role;
GRANT DELETE ON TABLE public.seller_review_summaries TO anon;
GRANT INSERT ON TABLE public.seller_review_summaries TO anon;
GRANT REFERENCES ON TABLE public.seller_review_summaries TO anon;
GRANT SELECT ON TABLE public.seller_review_summaries TO anon;
GRANT TRIGGER ON TABLE public.seller_review_summaries TO anon;
GRANT TRUNCATE ON TABLE public.seller_review_summaries TO anon;
GRANT UPDATE ON TABLE public.seller_review_summaries TO anon;
GRANT DELETE ON TABLE public.seller_review_summaries TO authenticated;
GRANT INSERT ON TABLE public.seller_review_summaries TO authenticated;
GRANT REFERENCES ON TABLE public.seller_review_summaries TO authenticated;
GRANT SELECT ON TABLE public.seller_review_summaries TO authenticated;
GRANT TRIGGER ON TABLE public.seller_review_summaries TO authenticated;
GRANT TRUNCATE ON TABLE public.seller_review_summaries TO authenticated;
GRANT UPDATE ON TABLE public.seller_review_summaries TO authenticated;
GRANT DELETE ON TABLE public.seller_review_summaries TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.seller_review_summaries TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.seller_review_summaries TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.seller_review_summaries TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.seller_review_summaries TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.seller_review_summaries TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.seller_review_summaries TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.seller_review_summaries TO service_role;
GRANT INSERT ON TABLE public.seller_review_summaries TO service_role;
GRANT REFERENCES ON TABLE public.seller_review_summaries TO service_role;
GRANT SELECT ON TABLE public.seller_review_summaries TO service_role;
GRANT TRIGGER ON TABLE public.seller_review_summaries TO service_role;
GRANT TRUNCATE ON TABLE public.seller_review_summaries TO service_role;
GRANT UPDATE ON TABLE public.seller_review_summaries TO service_role;
GRANT DELETE ON TABLE public.seller_reviews TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.seller_reviews TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.seller_reviews TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.seller_reviews TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.seller_reviews TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.seller_reviews TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.seller_reviews TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.seller_reviews TO service_role;
GRANT INSERT ON TABLE public.seller_reviews TO service_role;
GRANT REFERENCES ON TABLE public.seller_reviews TO service_role;
GRANT SELECT ON TABLE public.seller_reviews TO service_role;
GRANT TRIGGER ON TABLE public.seller_reviews TO service_role;
GRANT TRUNCATE ON TABLE public.seller_reviews TO service_role;
GRANT UPDATE ON TABLE public.seller_reviews TO service_role;
GRANT DELETE ON TABLE public.seller_verifications TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.seller_verifications TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.seller_verifications TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.seller_verifications TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.seller_verifications TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.seller_verifications TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.seller_verifications TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.seller_verifications TO service_role;
GRANT INSERT ON TABLE public.seller_verifications TO service_role;
GRANT REFERENCES ON TABLE public.seller_verifications TO service_role;
GRANT SELECT ON TABLE public.seller_verifications TO service_role;
GRANT TRIGGER ON TABLE public.seller_verifications TO service_role;
GRANT TRUNCATE ON TABLE public.seller_verifications TO service_role;
GRANT UPDATE ON TABLE public.seller_verifications TO service_role;
GRANT SELECT ON TABLE public.stores TO anon;
GRANT SELECT ON TABLE public.stores TO authenticated;
GRANT DELETE ON TABLE public.stores TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE public.stores TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE public.stores TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE public.stores TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE public.stores TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE public.stores TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE public.stores TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE public.stores TO service_role;
GRANT INSERT ON TABLE public.stores TO service_role;
GRANT REFERENCES ON TABLE public.stores TO service_role;
GRANT SELECT ON TABLE public.stores TO service_role;
GRANT TRIGGER ON TABLE public.stores TO service_role;
GRANT TRUNCATE ON TABLE public.stores TO service_role;
GRANT UPDATE ON TABLE public.stores TO service_role;
GRANT SELECT ON TABLE storage.bucket_lifecycle_states TO postgres;
GRANT DELETE ON TABLE storage.bucket_lifecycle_states TO service_role;
GRANT INSERT ON TABLE storage.bucket_lifecycle_states TO service_role;
GRANT REFERENCES ON TABLE storage.bucket_lifecycle_states TO service_role;
GRANT SELECT ON TABLE storage.bucket_lifecycle_states TO service_role;
GRANT TRIGGER ON TABLE storage.bucket_lifecycle_states TO service_role;
GRANT TRUNCATE ON TABLE storage.bucket_lifecycle_states TO service_role;
GRANT UPDATE ON TABLE storage.bucket_lifecycle_states TO service_role;
GRANT DELETE ON TABLE storage.buckets TO anon;
GRANT INSERT ON TABLE storage.buckets TO anon;
GRANT SELECT ON TABLE storage.buckets TO anon;
GRANT SELECT ON TABLE storage.buckets TO anon;
GRANT UPDATE ON TABLE storage.buckets TO anon;
GRANT DELETE ON TABLE storage.buckets TO authenticated;
GRANT INSERT ON TABLE storage.buckets TO authenticated;
GRANT SELECT ON TABLE storage.buckets TO authenticated;
GRANT UPDATE ON TABLE storage.buckets TO authenticated;
GRANT DELETE ON TABLE storage.buckets TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE storage.buckets TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE storage.buckets TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE storage.buckets TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE storage.buckets TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE storage.buckets TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE storage.buckets TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE storage.buckets TO service_role;
GRANT INSERT ON TABLE storage.buckets TO service_role;
GRANT REFERENCES ON TABLE storage.buckets TO service_role;
GRANT SELECT ON TABLE storage.buckets TO service_role;
GRANT TRIGGER ON TABLE storage.buckets TO service_role;
GRANT TRUNCATE ON TABLE storage.buckets TO service_role;
GRANT UPDATE ON TABLE storage.buckets TO service_role;
GRANT DELETE ON TABLE storage.buckets_analytics TO anon;
GRANT INSERT ON TABLE storage.buckets_analytics TO anon;
GRANT SELECT ON TABLE storage.buckets_analytics TO anon;
GRANT UPDATE ON TABLE storage.buckets_analytics TO anon;
GRANT DELETE ON TABLE storage.buckets_analytics TO authenticated;
GRANT INSERT ON TABLE storage.buckets_analytics TO authenticated;
GRANT SELECT ON TABLE storage.buckets_analytics TO authenticated;
GRANT UPDATE ON TABLE storage.buckets_analytics TO authenticated;
GRANT DELETE ON TABLE storage.buckets_analytics TO service_role;
GRANT INSERT ON TABLE storage.buckets_analytics TO service_role;
GRANT REFERENCES ON TABLE storage.buckets_analytics TO service_role;
GRANT SELECT ON TABLE storage.buckets_analytics TO service_role;
GRANT TRIGGER ON TABLE storage.buckets_analytics TO service_role;
GRANT TRUNCATE ON TABLE storage.buckets_analytics TO service_role;
GRANT UPDATE ON TABLE storage.buckets_analytics TO service_role;
GRANT SELECT ON TABLE storage.buckets_vectors TO anon;
GRANT SELECT ON TABLE storage.buckets_vectors TO authenticated;
GRANT SELECT ON TABLE storage.buckets_vectors TO service_role;
GRANT SELECT ON TABLE storage.lifecycle_abandoned_artifacts TO postgres;
GRANT DELETE ON TABLE storage.lifecycle_abandoned_artifacts TO service_role;
GRANT INSERT ON TABLE storage.lifecycle_abandoned_artifacts TO service_role;
GRANT REFERENCES ON TABLE storage.lifecycle_abandoned_artifacts TO service_role;
GRANT SELECT ON TABLE storage.lifecycle_abandoned_artifacts TO service_role;
GRANT TRIGGER ON TABLE storage.lifecycle_abandoned_artifacts TO service_role;
GRANT TRUNCATE ON TABLE storage.lifecycle_abandoned_artifacts TO service_role;
GRANT UPDATE ON TABLE storage.lifecycle_abandoned_artifacts TO service_role;
GRANT DELETE ON TABLE storage.objects TO anon;
GRANT INSERT ON TABLE storage.objects TO anon;
GRANT SELECT ON TABLE storage.objects TO anon;
GRANT SELECT ON TABLE storage.objects TO anon;
GRANT UPDATE ON TABLE storage.objects TO anon;
GRANT DELETE ON TABLE storage.objects TO authenticated;
GRANT INSERT ON TABLE storage.objects TO authenticated;
GRANT SELECT ON TABLE storage.objects TO authenticated;
GRANT UPDATE ON TABLE storage.objects TO authenticated;
GRANT DELETE ON TABLE storage.objects TO postgres WITH GRANT OPTION;
GRANT INSERT ON TABLE storage.objects TO postgres WITH GRANT OPTION;
GRANT REFERENCES ON TABLE storage.objects TO postgres WITH GRANT OPTION;
GRANT SELECT ON TABLE storage.objects TO postgres WITH GRANT OPTION;
GRANT TRIGGER ON TABLE storage.objects TO postgres WITH GRANT OPTION;
GRANT TRUNCATE ON TABLE storage.objects TO postgres WITH GRANT OPTION;
GRANT UPDATE ON TABLE storage.objects TO postgres WITH GRANT OPTION;
GRANT DELETE ON TABLE storage.objects TO service_role;
GRANT INSERT ON TABLE storage.objects TO service_role;
GRANT REFERENCES ON TABLE storage.objects TO service_role;
GRANT SELECT ON TABLE storage.objects TO service_role;
GRANT TRIGGER ON TABLE storage.objects TO service_role;
GRANT TRUNCATE ON TABLE storage.objects TO service_role;
GRANT UPDATE ON TABLE storage.objects TO service_role;
GRANT SELECT ON TABLE storage.s3_multipart_uploads TO anon;
GRANT SELECT ON TABLE storage.s3_multipart_uploads TO authenticated;
GRANT DELETE ON TABLE storage.s3_multipart_uploads TO service_role;
GRANT INSERT ON TABLE storage.s3_multipart_uploads TO service_role;
GRANT REFERENCES ON TABLE storage.s3_multipart_uploads TO service_role;
GRANT SELECT ON TABLE storage.s3_multipart_uploads TO service_role;
GRANT TRIGGER ON TABLE storage.s3_multipart_uploads TO service_role;
GRANT TRUNCATE ON TABLE storage.s3_multipart_uploads TO service_role;
GRANT UPDATE ON TABLE storage.s3_multipart_uploads TO service_role;
GRANT SELECT ON TABLE storage.s3_multipart_uploads_parts TO anon;
GRANT SELECT ON TABLE storage.s3_multipart_uploads_parts TO authenticated;
GRANT DELETE ON TABLE storage.s3_multipart_uploads_parts TO service_role;
GRANT INSERT ON TABLE storage.s3_multipart_uploads_parts TO service_role;
GRANT REFERENCES ON TABLE storage.s3_multipart_uploads_parts TO service_role;
GRANT SELECT ON TABLE storage.s3_multipart_uploads_parts TO service_role;
GRANT TRIGGER ON TABLE storage.s3_multipart_uploads_parts TO service_role;
GRANT TRUNCATE ON TABLE storage.s3_multipart_uploads_parts TO service_role;
GRANT UPDATE ON TABLE storage.s3_multipart_uploads_parts TO service_role;
GRANT SELECT ON TABLE storage.vector_indexes TO anon;
GRANT SELECT ON TABLE storage.vector_indexes TO authenticated;
GRANT SELECT ON TABLE storage.vector_indexes TO service_role;

-- PUBLIC FUNCTIONS / PROCEDURES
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
$function$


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
$function$


CREATE OR REPLACE FUNCTION public.cancel_accepted_order(p_order_id uuid, p_reason text, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_order public.product_orders%rowtype; v_is_buyer boolean;
begin
  if auth.uid() is null then raise exception 'Authentication required' using errcode='42501'; end if;
  select * into v_order from public.product_orders where id=p_order_id for update;
  if not found or auth.uid() not in (v_order.buyer_id,v_order.seller_id) then raise exception 'Order not found or not accessible' using errcode='42501'; end if;
  if v_order.status<>'accepted' then raise exception 'Only accepted orders can be cancelled through this action' using errcode='23514'; end if;
  v_is_buyer:=auth.uid()=v_order.buyer_id;
  if v_is_buyer then
    if p_reason<>'buyer_request' then raise exception 'Invalid buyer cancellation reason' using errcode='23514'; end if;
  else
    if p_reason not in ('item_damaged','item_missing','stock_error') or p_note is null or length(btrim(p_note))<8 then
      raise exception 'Seller cancellation requires a valid reason and an explanation' using errcode='23514'; end if;
  end if;
  update public.product_orders set status='cancelled',cancellation_reason=p_reason,cancellation_note=nullif(btrim(p_note),'') where id=p_order_id;
end;
$function$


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
$function$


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
$function$


CREATE OR REPLACE FUNCTION public.create_user_notification(p_user_id uuid, p_type text, p_title text, p_body text, p_data jsonb, p_event_key text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  insert into public.notifications(user_id, type, title, body, data, event_key)
  values (p_user_id, p_type, p_title, p_body, coalesce(p_data, '{}'::jsonb), p_event_key)
  on conflict (event_key) do nothing;
$function$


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
$function$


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
$function$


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
$function$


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
$function$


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
$function$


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
$function$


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
$function$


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
$function$


CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  chosen_gender text;
begin
  chosen_gender := nullif(pg_catalog.btrim(new.raw_user_meta_data ->> 'gender'), '');
  if chosen_gender is not null and chosen_gender not in ('male', 'female') then
    raise exception 'Invalid member gender';
  end if;

  insert into public.profiles (id, display_name, avatar_url, gender)
  values (
    new.id,
    nullif(pg_catalog.btrim(new.raw_user_meta_data ->> 'display_name'), ''),
    nullif(pg_catalog.btrim(new.raw_user_meta_data ->> 'avatar_url'), ''),
    chosen_gender
  )
  on conflict (id) do nothing;

  return new;
end;
$function$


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
$function$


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
$function$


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
$function$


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
$function$


CREATE OR REPLACE FUNCTION public.notify_offer_activity()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_type text;
  v_title text;
  v_body text;
  v_recipient uuid;
begin
  if tg_op = 'INSERT' then
    v_type := 'new_offer'; v_title := 'عرض سعر جديد';
    v_body := 'وصلك عرض سعر جديد على أحد منتجاتك';
    v_recipient := new.seller_id;
  elsif new.status is distinct from old.status then
    if new.status = 'accepted' then
      v_type := 'offer_accepted'; v_title := 'تم قبول العرض'; v_body := 'تم قبول عرض السعر الذي قدمته';
    elsif new.status = 'rejected' then
      v_type := 'offer_rejected'; v_title := 'تم رفض العرض'; v_body := 'لم يتم قبول عرض السعر';
    else
      return new;
    end if;
    v_recipient := new.buyer_id;
  else
    return new;
  end if;
  perform public.create_user_notification(
    v_recipient, v_type, v_title, v_body,
    jsonb_build_object('offer_id', new.id, 'product_id', new.product_id),
    'offer:' || new.id::text || ':' || coalesce(new.status, 'created') || ':' || tg_op
  );
  return new;
end;
$function$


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
$function$


CREATE OR REPLACE FUNCTION public.process_pending_product_orders()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  update public.product_orders
  set status = 'expired', updated_at = now()
  where status = 'pending'
    and expires_at <= now();

  update public.product_orders
  set status = 'expired', updated_at = now()
  where status = 'accepted'
    and hold_expires_at is not null
    and hold_expires_at <= now();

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
$function$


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
$function$


CREATE OR REPLACE FUNCTION public.request_order_postponement(p_order_id uuid, p_requested_until timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_order public.product_orders%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required' using errcode='42501'; end if;
  select * into v_order from public.product_orders where id=p_order_id for update;
  if not found or v_order.buyer_id<>auth.uid() then raise exception 'Order not found or not accessible' using errcode='42501'; end if;
  if v_order.status<>'accepted' or v_order.hold_expires_at<=now() then raise exception 'Order is not eligible for postponement' using errcode='23514'; end if;
  if v_order.postponement_extension_count>=1 or v_order.postponement_requested_at is not null then raise exception 'Only one postponement request is allowed' using errcode='23514'; end if;
  if p_requested_until<=v_order.hold_expires_at or p_requested_until>now()+interval '7 days' then raise exception 'Requested deadline must extend the current hold by no more than 7 days' using errcode='23514'; end if;
  update public.product_orders set postponement_requested_at=now(),postponement_requested_until=p_requested_until where id=p_order_id;
  perform public.create_user_notification(v_order.seller_id,'order_updated','طلب تأجيل طلب الشراء','طلب المشتري تمديد مهلة الحجز. يرجى مراجعة الطلب.',
    jsonb_build_object('order_id',p_order_id),'order:'||p_order_id::text||':postponement-request');
end;
$function$


CREATE OR REPLACE FUNCTION public.reset_product_moderation_after_image_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  affected_product_id uuid;
  affected_owner_id uuid;
begin
  if tg_op = 'DELETE' then
    affected_product_id := old.product_id;
  else
    affected_product_id := new.product_id;
  end if;

  select p.owner_id
    into affected_owner_id
  from public.products p
  where p.id = affected_product_id;

  if affected_owner_id is not null then
    update public.products
       set status = 'draft'
     where id = affected_product_id
       and status = 'published';

    insert into public.product_moderation (
      product_id, owner_id, status, result, reviewed_at, updated_at
    )
    values (affected_product_id, affected_owner_id, 'pending', null, null, now())
    on conflict (product_id) do update
      set owner_id = excluded.owner_id,
          status = 'pending',
          result = null,
          reviewed_at = null,
          updated_at = now();
  end if;

  return null;
end;
$function$


CREATE OR REPLACE FUNCTION public.respond_order_postponement(p_order_id uuid, p_approve boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_order public.product_orders%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required' using errcode='42501'; end if;
  select * into v_order from public.product_orders where id=p_order_id for update;
  if not found or v_order.seller_id<>auth.uid() then raise exception 'Order not found or not accessible' using errcode='42501'; end if;
  if v_order.status<>'accepted' or v_order.postponement_requested_at is null or v_order.hold_expires_at<=now() then raise exception 'No active postponement request' using errcode='23514'; end if;
  update public.product_orders set hold_expires_at=case when p_approve then v_order.postponement_requested_until else hold_expires_at end,
    postponement_extension_count=postponement_extension_count+case when p_approve then 1 else 0 end,
    postponement_requested_at=null,postponement_requested_until=null where id=p_order_id;
  perform public.create_user_notification(v_order.buyer_id,'order_updated',
    case when p_approve then 'تمت الموافقة على التأجيل' else 'لم يوافق البائع على التأجيل' end,
    case when p_approve then 'وافق البائع على تمديد مهلة الحجز.' else 'رفض البائع تمديد مهلة الحجز. ما زالت المهلة الأصلية سارية.' end,
    jsonb_build_object('order_id',p_order_id),'order:'||p_order_id::text||case when p_approve then ':postponement-approved' else ':postponement-declined' end);
end;
$function$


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
$function$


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
$function$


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
$function$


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
$function$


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
$function$


CREATE OR REPLACE FUNCTION public.set_seller_public_location_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  new.updated_at = now();
  return new;
end;
$function$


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
$function$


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
$function$


CREATE OR REPLACE FUNCTION public.validate_product_offer_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE
  v_owner_id uuid;
  v_currency text;
  v_product_status text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  SELECT p.owner_id, p.currency, p.status
    INTO v_owner_id, v_currency, v_product_status
  FROM public.products p
  WHERE p.id = NEW.product_id;

  IF NOT FOUND OR v_product_status <> 'published' THEN
    RAISE EXCEPTION 'Product is not available for offers' USING ERRCODE = '23514';
  END IF;

  IF v_owner_id = auth.uid() THEN
    RAISE EXCEPTION 'You cannot make an offer on your own product' USING ERRCODE = '23514';
  END IF;

  NEW.buyer_id := auth.uid();
  NEW.seller_id := v_owner_id;
  NEW.currency := v_currency;
  NEW.status := 'pending';
  NEW.created_at := now();
  NEW.updated_at := now();

  RETURN NEW;
END;
$function$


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
$function$


CREATE OR REPLACE FUNCTION public.validate_product_order_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare v_owner_id uuid; v_price numeric; v_currency text; v_product_status text; v_has_variants boolean; v_available integer;
  v_variant_color text; v_variant_size text; v_reserved_by_order_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required' using errcode='42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended(new.product_id::text||':'||auth.uid()::text,0));
  if exists(select 1 from public.product_orders o where o.product_id=new.product_id and o.buyer_id=auth.uid() and o.status in ('pending','accepted','delivered')) then
    raise exception 'An active purchase request already exists for this product' using errcode='23505';
  end if;
  select p.owner_id,p.price,p.currency,p.status,p.has_variants,p.reserved_by_order_id
  into v_owner_id,v_price,v_currency,v_product_status,v_has_variants,v_reserved_by_order_id
  from public.products p where p.id=new.product_id for update;
  if not found or v_product_status<>'published' then raise exception 'Product is not available for purchase' using errcode='23514'; end if;
  if v_owner_id=auth.uid() then raise exception 'You cannot purchase your own product' using errcode='23514'; end if;
  if v_price<=0 then raise exception 'Product price must be greater than zero' using errcode='23514'; end if;
  if not v_has_variants and v_reserved_by_order_id is not null then raise exception 'out_of_stock' using errcode='23514'; end if;
  if v_has_variants then
    if new.variant_id is null or new.quantity<1 then raise exception 'Choose a product variant and quantity' using errcode='23514'; end if;
    select v.quantity,v.color,v.size into v_available,v_variant_color,v_variant_size from public.product_variants v where v.id=new.variant_id and v.product_id=new.product_id;
    if not found or new.quantity>v_available then raise exception 'out_of_stock' using errcode='23514'; end if;
    new.variant_color:=v_variant_color; new.variant_size:=v_variant_size;
  else
    if new.variant_id is not null or new.quantity<>1 then raise exception 'Single-unit listings can only be requested one at a time' using errcode='23514'; end if;
    new.variant_color:=null; new.variant_size:=null;
  end if;
  new.buyer_id:=auth.uid(); new.seller_id:=v_owner_id; new.agreed_price:=v_price*new.quantity; new.currency:=v_currency;
  new.status:='pending'; new.created_at:=now(); new.updated_at:=now(); new.expires_at:=now()+interval '48 hours'; new.reminder_sent_at:=null;
  return new;
end;
$function$


CREATE OR REPLACE FUNCTION public.validate_product_order_status_transition()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_owner_id uuid;
  v_price numeric;
  v_currency text;
  v_product_status text;
  v_has_variants boolean;
  v_rows integer;
begin
  if new.status is distinct from old.status then
    if not (
      (old.status = 'pending' and new.status in ('accepted', 'rejected', 'cancelled', 'expired'))
      or (old.status = 'accepted' and new.status in ('cancelled', 'expired', 'delivered'))
      or (old.status = 'delivered' and new.status = 'completed')
    ) then
      raise exception 'Invalid purchase-order status transition: % -> %', old.status, new.status using errcode = '23514';
    end if;

    if new.status = 'accepted' then
      select p.owner_id, p.price, p.currency, p.status, p.has_variants
      into v_owner_id, v_price, v_currency, v_product_status, v_has_variants
      from public.products p where p.id = new.product_id for update;

      if not found or v_product_status <> 'published' or v_owner_id <> new.seller_id
        or v_price * new.quantity <> new.agreed_price or v_currency <> new.currency
        or v_has_variants <> (new.variant_id is not null) then
        raise exception 'The product price or availability changed; refresh the listing before accepting' using errcode = '23514';
      end if;

      if new.variant_id is not null then
        update public.product_variants set quantity = quantity - new.quantity
        where id = new.variant_id and product_id = new.product_id and quantity >= new.quantity;
        get diagnostics v_rows = row_count;
        if v_rows = 0 then raise exception 'out_of_stock' using errcode = '23514'; end if;
      else
        update public.products set status = 'archived', reserved_by_order_id = new.id
        where id = new.product_id and owner_id = new.seller_id and status = 'published' and reserved_by_order_id is null;
        get diagnostics v_rows = row_count;
        if v_rows = 0 then raise exception 'out_of_stock' using errcode = '23514'; end if;
      end if;

      new.hold_expires_at := now() + interval '24 hours';
      new.postponement_requested_at := null;
      new.postponement_requested_until := null;
      new.postponement_extension_count := 0;
      new.stock_restored_at := null;
      new.cancellation_reason := null;
      new.cancellation_note := null;
    elsif old.status = 'accepted' and new.status in ('cancelled', 'expired') then
      if old.stock_restored_at is null then
        if old.variant_id is not null then
          update public.product_variants set quantity = quantity + old.quantity
          where id = old.variant_id and product_id = old.product_id;
        else
          update public.products set status = 'published', reserved_by_order_id = null
          where id = old.product_id and reserved_by_order_id = old.id;
        end if;
        new.stock_restored_at := now();
      end if;
      new.postponement_requested_at := null;
      new.postponement_requested_until := null;
    elsif old.status = 'accepted' and new.status = 'delivered' then
      if old.variant_id is null then
        update public.products set status = 'archived', reserved_by_order_id = null
        where id = old.product_id and reserved_by_order_id = old.id;
      end if;
      new.postponement_requested_at := null;
      new.postponement_requested_until := null;
    end if;
  end if;
  new.updated_at := now();
  return new;
end;
$function$



-- PUBLIC TRIGGERS
CREATE TRIGGER set_ai_model_pricing_audit BEFORE UPDATE ON ai_model_pricing FOR EACH ROW EXECUTE FUNCTION set_ai_usage_admin_audit();
CREATE TRIGGER set_ai_usage_limits_audit BEFORE UPDATE ON ai_usage_limits FOR EACH ROW EXECUTE FUNCTION set_ai_usage_admin_audit();
CREATE TRIGGER set_ai_usage_settings_audit BEFORE UPDATE ON ai_usage_settings FOR EACH ROW EXECUTE FUNCTION set_ai_usage_admin_audit();
CREATE TRIGGER apply_gender_change_request_trigger BEFORE UPDATE OF status ON gender_change_requests FOR EACH ROW EXECUTE FUNCTION apply_gender_change_request();
CREATE TRIGGER trg_notify_new_message AFTER INSERT ON messages FOR EACH ROW EXECUTE FUNCTION notify_new_message();
CREATE TRIGGER push_notifications_insert AFTER INSERT ON notifications FOR EACH ROW EXECUTE FUNCTION dispatch_kenza_push_notification();
CREATE TRIGGER product_images_reset_moderation AFTER INSERT OR DELETE OR UPDATE ON product_images FOR EACH ROW EXECUTE FUNCTION reset_product_moderation_after_image_change();
CREATE TRIGGER trg_notify_offer_activity AFTER INSERT OR UPDATE OF status ON product_offers FOR EACH ROW EXECUTE FUNCTION notify_offer_activity();
CREATE TRIGGER trg_validate_product_offer_insert BEFORE INSERT ON product_offers FOR EACH ROW EXECUTE FUNCTION validate_product_offer_insert();
CREATE TRIGGER trg_validate_product_offer_status_transition BEFORE UPDATE OF status ON product_offers FOR EACH ROW EXECUTE FUNCTION validate_product_offer_status_transition();
CREATE TRIGGER trg_notify_order_activity AFTER INSERT OR UPDATE OF status ON product_orders FOR EACH ROW EXECUTE FUNCTION notify_order_activity();
CREATE TRIGGER trg_set_product_order_expiry BEFORE INSERT ON product_orders FOR EACH ROW EXECUTE FUNCTION set_product_order_expiry();
CREATE TRIGGER trg_validate_product_order_insert BEFORE INSERT ON product_orders FOR EACH ROW EXECUTE FUNCTION validate_product_order_insert();
CREATE TRIGGER trg_validate_product_order_status_transition BEFORE UPDATE OF status ON product_orders FOR EACH ROW EXECUTE FUNCTION validate_product_order_status_transition();
CREATE TRIGGER products_require_image_moderation BEFORE INSERT OR UPDATE ON products FOR EACH ROW EXECUTE FUNCTION guard_product_publication_with_moderation();
CREATE TRIGGER trg_guard_product_variant_mode BEFORE INSERT OR UPDATE OF has_variants, owner_id ON products FOR EACH ROW EXECUTE FUNCTION guard_product_variant_mode();
CREATE TRIGGER guard_profile_gender_change_trigger BEFORE UPDATE OF gender ON profiles FOR EACH ROW EXECUTE FUNCTION guard_profile_gender_change();
CREATE TRIGGER sync_member_public_profile_after_profile_change AFTER INSERT OR UPDATE OF display_name, avatar_url ON profiles FOR EACH ROW EXECUTE FUNCTION sync_member_public_profile();
CREATE TRIGGER trg_set_seller_public_location_updated_at BEFORE UPDATE ON seller_public_locations FOR EACH ROW EXECUTE FUNCTION set_seller_public_location_updated_at();

-- PUBLIC VIEWS
CREATE OR REPLACE VIEW public.ai_usage_daily_summary WITH (security_invoker=true) AS  SELECT date_trunc('day'::text, (consumed_at AT TIME ZONE 'utc'::text)) AS usage_day_utc,
    service_key,
    model,
    tier,
    count(*) AS gemini_attempts,
    count(DISTINCT user_id) AS active_users,
    (COALESCE(sum(input_tokens), (0)::numeric))::bigint AS input_tokens,
    (COALESCE(sum(output_tokens), (0)::numeric))::bigint AS output_tokens,
    sum(estimated_cost_usd) AS estimated_cost_usd
   FROM ai_usage_events
  GROUP BY (date_trunc('day'::text, (consumed_at AT TIME ZONE 'utc'::text))), service_key, model, tier;;

CREATE OR REPLACE VIEW public.ai_usage_monthly_overview WITH (security_invoker=true) AS  WITH month_usage AS (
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
     CROSS JOIN settings);;

CREATE OR REPLACE VIEW public.seller_public_badges WITH (security_invoker=true) AS  SELECT seller_verifications.seller_id,
    seller_verifications.verification_type AS badge_type,
    seller_verifications.reviewed_at AS verified_at
   FROM seller_verifications
  WHERE (seller_verifications.status = 'verified'::text)
UNION ALL
 SELECT seller_phone_badge_status.seller_id,
    'phone'::text AS badge_type,
    seller_phone_badge_status.verified_at
   FROM seller_phone_badge_status;;

CREATE OR REPLACE VIEW public.seller_public_reviews WITH (security_invoker=true) AS  SELECT id,
    seller_id,
    rating,
    comment,
    created_at
   FROM seller_reviews
  WHERE (status = 'published'::text);;

CREATE OR REPLACE VIEW public.seller_review_summaries WITH (security_invoker=true) AS  SELECT seller_id,
    round(avg(rating), 2) AS average_rating,
    count(*) AS review_count
   FROM seller_reviews
  WHERE (status = 'published'::text)
  GROUP BY seller_id;;