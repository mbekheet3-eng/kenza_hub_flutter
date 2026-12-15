-- Async product image review with automatic retry (2026-12-15).
--
-- The review-product-images edge function now sends all images in ONE
-- Gemini call and may finish in the background (EdgeRuntime.waitUntil).
-- This migration adds the safety net so a review can never get stuck:
--   * attempt_count / next_retry_at / last_error on product_moderation
--   * a single-use claim token (SHA-256 hash only) that the cron job
--     below uses to re-invoke the function without any stored secret
--   * service-role-only quota RPCs that count usage against the product
--     owner when the retry runs without a seller JWT
--   * pg_cron job every 5 minutes retrying stuck "processing" rows
--     (>5 min) and retryable "review_required" rows, max 5 attempts
--     with exponential backoff, then notifying the seller.
--
-- Per-environment setup (not in this file, values differ TEST/PROD):
--   select vault.create_secret('https://<project-ref>.supabase.co',
--                              'kenza_project_url');
-- Without that vault entry (or without pg_net) the cron job is a no-op.

create extension if not exists pg_net;
create extension if not exists pg_cron;

alter table public.product_moderation
  add column if not exists attempt_count integer not null default 0,
  add column if not exists next_retry_at timestamptz,
  add column if not exists last_error text,
  add column if not exists retry_claim_hash text,
  add column if not exists retry_claim_expires_at timestamptz;

create index if not exists product_moderation_retry_idx
  on public.product_moderation (status, next_retry_at)
  where next_retry_at is not null;

-- ---------------------------------------------------------------------
-- Quota RPCs for internal retries (no seller JWT). Same limits and
-- accounting as consume/finish_ai_usage_attempt, but the user is given
-- explicitly, so execution is restricted to service_role only.
-- ---------------------------------------------------------------------
create or replace function public.consume_ai_usage_attempt_for_user(
  p_user_id uuid,
  p_service_key text,
  p_request_id uuid,
  p_attempt_no integer,
  p_model text
)
returns jsonb
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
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

create or replace function public.finish_ai_usage_attempt_for_user(
  p_user_id uuid,
  p_service_key text,
  p_request_id uuid,
  p_attempt_no integer,
  p_http_status integer,
  p_succeeded boolean,
  p_input_tokens bigint default null,
  p_output_tokens bigint default null
)
returns boolean
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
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

revoke all on function public.consume_ai_usage_attempt_for_user(uuid, text, uuid, integer, text)
  from public, anon, authenticated;
revoke all on function public.finish_ai_usage_attempt_for_user(uuid, text, uuid, integer, integer, boolean, bigint, bigint)
  from public, anon, authenticated;
grant execute on function public.consume_ai_usage_attempt_for_user(uuid, text, uuid, integer, text)
  to service_role;
grant execute on function public.finish_ai_usage_attempt_for_user(uuid, text, uuid, integer, integer, boolean, bigint, bigint)
  to service_role;

-- ---------------------------------------------------------------------
-- Cron retry: claim stuck/retryable reviews and re-invoke the function.
-- Authentication is a single-use random claim token; only its SHA-256
-- hash is stored, so no API secret lives in the database.
-- ---------------------------------------------------------------------
create or replace function public.retry_stuck_product_image_reviews()
returns integer
language plpgsql
security definer
set search_path to ''
as $function$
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

revoke all on function public.retry_stuck_product_image_reviews()
  from public, anon, authenticated;
grant execute on function public.retry_stuck_product_image_reviews()
  to service_role;

select cron.unschedule(jobid) from cron.job
where jobname = 'kenza-retry-product-image-reviews';

select cron.schedule(
  'kenza-retry-product-image-reviews',
  '*/5 * * * *',
  'select public.retry_stuck_product_image_reviews()'
);
