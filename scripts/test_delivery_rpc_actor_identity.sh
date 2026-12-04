#!/usr/bin/env bash
set -euo pipefail

MIGRATION_PATH="supabase/migrations/20261204120000_secure_delivery_rpc_actor_identity.sql"
if [[ ! -f "$MIGRATION_PATH" ]]; then
  echo "Missing migration: $MIGRATION_PATH" >&2
  exit 1
fi

psql -v ON_ERROR_STOP=1 <<'SQL'
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then execute 'create role anon'; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then execute 'create role authenticated'; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then execute 'create role service_role'; end if;
end;
$$;

drop function if exists public.accept_product_offer_with_delivery(uuid, uuid, numeric);
drop function if exists public.create_delivery_product_order(uuid, uuid, uuid, integer, uuid, text, text, double precision, double precision, numeric);
create schema if not exists auth;

create or replace function auth.jwt()
returns jsonb
language sql
stable
as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), '')::jsonb, '{}'::jsonb);
$$;

create or replace function auth.uid()
returns uuid
language sql
stable
as $$
  select nullif(auth.jwt() ->> 'sub', '')::uuid;
$$;

grant usage on schema auth, public to anon, authenticated, service_role;
grant execute on function auth.jwt() to anon, authenticated, service_role;
grant execute on function auth.uid() to anon, authenticated, service_role;

create or replace function public.accept_product_offer_with_delivery(
  p_offer_id uuid,
  p_actor_id uuid,
  p_verified_road_distance_km numeric
)
returns uuid
language plpgsql
security definer
set search_path to ''
as $function$
begin
  if p_actor_id is null or p_offer_id is null or p_verified_road_distance_km is null
     or p_verified_road_distance_km <= 0 then
    raise exception 'Invalid offer acceptance request' using errcode = '22023';
  end if;
  return p_offer_id;
end;
$function$;

create or replace function public.create_delivery_product_order(
  p_buyer_id uuid,
  p_product_id uuid,
  p_variant_id uuid,
  p_quantity integer,
  p_service_area_id uuid,
  p_delivery_address text,
  p_delivery_landmark text,
  p_delivery_latitude double precision,
  p_delivery_longitude double precision,
  p_delivery_road_distance_km numeric
)
returns uuid
language plpgsql
security definer
set search_path to ''
as $function$
begin
 if p_buyer_id is null or p_product_id is null or p_service_area_id is null
     or p_delivery_address is null then
    raise exception 'Invalid delivery snapshot' using errcode = '22023';
  end if;
  return p_product_id;
end;
$function$;

grant execute on function public.accept_product_offer_with_delivery(uuid, uuid, numeric) to service_role;
grant execute on function public.create_delivery_product_order(
  uuid, uuid, uuid, integer, uuid, text, text, double precision, double precision, numeric
) to service_role;
SQL

psql -v ON_ERROR_STOP=1 -f "$MIGRATION_PATH"

psql -v ON_ERROR_STOP=1 <<'SQL'
do $$
declare
  offer_def text;
  order_def text;
begin
  select pg_get_functiondef('public.accept_product_offer_with_delivery(uuid,uuid,numeric)'::regprocedure)
    into offer_def;
  select pg_get_functiondef('public.create_delivery_product_order(uuid,uuid,uuid,integer,uuid,text,text,double precision,double precision,numeric)'::regprocedure)
    into order_def;

  if position('auth.jwt() ->> ''role''' in offer_def) = 0
     or position('auth.uid() <> p_actor_id' in offer_def) = 0 then
    raise exception 'Offer RPC identity guard was not installed';
  end if;
  if position('auth.jwt() ->> ''role''' in order_def) = 0
     or position('auth.uid() <> p_buyer_id' in order_def) = 0 then
    raise exception 'Product-order RPC identity guard was not installed';
  end if;

  if has_function_privilege('anon', 'public.accept_product_offer_with_delivery(uuid,uuid,numeric)', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.accept_product_offer_with_delivery(uuid,uuid,numeric)', 'EXECUTE')
     or not has_function_privilege('service_role', 'public.accept_product_offer_with_delivery(uuid,uuid,numeric)', 'EXECUTE') then
    raise exception 'Unexpected offer RPC grants';
  end if;
  if has_function_privilege('anon', 'public.create_delivery_product_order(uuid,uuid,uuid,integer,uuid,text,text,double precision,double precision,numeric)', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.create_delivery_product_order(uuid,uuid,uuid,integer,uuid,text,text,double precision,double precision,numeric)', 'EXECUTE')
     or not has_function_privilege('service_role', 'public.create_delivery_product_order(uuid,uuid,uuid,integer,uuid,text,text,double precision,double precision,numeric)', 'EXECUTE') then
    raise exception 'Unexpected product-order RPC grants';
  end if;
end;
$$;

-- Exercise the intentional backend service_role bypass.
set role service_role;
select set_config('request.jwt.claims', '{"role":"service_role"}', false);
select public.create_delivery_product_order(
  '11111111-1111-4111-8111-111111111111',
  '22222222-2222-4222-8222-222222222222',
  null, 1,
  '33333333-3333-4333-8333-333333333333',
  'Fixture address', null, 30.0, 31.0, 4.0
);
select public.accept_product_offer_with_delivery(
  '44444444-4444-4444-8444-444444444444',
  '55555555-5555-4555-8555-555555555555',
  4.0
);
reset role;

-- Temporarily grant authenticated in this disposable fixture only so the
-- non-service-role identity guard can be exercised directly.
grant execute on function public.accept_product_offer_with_delivery(uuid, uuid, numeric) to authenticated;
grant execute on function public.create_delivery_product_order(
  uuid, uuid, uuid, integer, uuid, text, text, double precision, double precision, numeric
) to authenticated;

set role authenticated;
select set_config('request.jwt.claims',
  '{"role":"authenticated","sub":"11111111-1111-4111-8111-111111111111"}', false);

-- A caller may act as their own authenticated identity.
select public.create_delivery_product_order(
  '11111111-1111-4111-8111-111111111111',
  '22222222-2222-4222-8222-222222222222',
  null, 1,
  '33333333-3333-4333-8333-333333333333',
  'Fixture address', null, 30.0, 31.0, 4.0
);
select public.accept_product_offer_with_delivery(
  '44444444-4444-4444-8444-444444444444',
  '11111111-1111-4111-8111-111111111111',
  4.0
);

do $$
begin
  begin
    perform public.create_delivery_product_order(
      '99999999-9999-4999-8999-999999999999',
      '22222222-2222-4222-8222-222222222222',
      null, 1,
      '33333333-3333-4333-8333-333333333333',
      'Fixture address', null, 30.0, 31.0, 4.0
    );
    raise exception 'Expected mismatched buyer identity to be rejected';
  exception when sqlstate '42501' then
    null;
  end;

  begin
    perform public.accept_product_offer_with_delivery(
      '44444444-4444-4444-8444-444444444444',
      '99999999-9999-4999-8999-999999999999',
      4.0
    );
    raise exception 'Expected mismatched actor identity to be rejected';
  exception when sqlstate '42501' then
    null;
  end;
end;
$$;
reset role;

revoke execute on function public.accept_product_offer_with_delivery(uuid, uuid, numeric) from authenticated;
revoke execute on function public.create_delivery_product_order(
  uuid, uuid, uuid, integer, uuid, text, text, double precision, double precision, numeric
) from authenticated;

SQL

echo "PASS: delivery RPC actor identity guards and grants"
