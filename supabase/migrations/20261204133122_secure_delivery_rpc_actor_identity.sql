-- Harden delivery RPC identity handling without depending on bundle tables.
-- MAIN currently exposes these RPCs to service_role only; their Edge Functions
-- verify the caller's JWT before invoking them. This database guard adds
-- defense-in-depth if authenticated execution is ever enabled in the future.
-- service_role bypass is intentional because the Edge Functions use an admin
-- client only after validating the end-user token.
--
-- The old draft migrations depended on create_delivery_bundle_order, which is
-- not present in MAIN while the bundle feature is disabled. This migration
-- targets only the two delivery RPCs that exist in MAIN.

do $migration$
declare
  v_def text;
  v_old text;
  v_new text;
begin
  select pg_get_functiondef(p.oid)
    into v_def
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname = 'accept_product_offer_with_delivery'
    and pg_get_function_identity_arguments(p.oid) =
      'p_offer_id uuid, p_actor_id uuid, p_verified_road_distance_km numeric';

  if v_def is null then
    raise exception 'accept_product_offer_with_delivery not found with expected signature';
  end if;

  v_old := E'begin\n  if p_actor_id is null';
  v_new := E'begin\n  if coalesce(auth.jwt() ->> ''role'', '''') <> ''service_role''\n     and (auth.uid() is null or auth.uid() <> p_actor_id) then\n    raise exception ''Authenticated actor does not match the session'' using errcode = ''42501'';\n  end if;\n\n  if p_actor_id is null';

  if position(v_old in v_def) > 0 then
    v_def := replace(v_def, v_old, v_new);
    execute v_def;
  elsif position('auth.jwt() ->> ''role''' in v_def) = 0 then
    raise exception 'Unexpected accept_product_offer_with_delivery definition';
  end if;

  select pg_get_functiondef(p.oid)
    into v_def
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public'
    and p.proname = 'create_delivery_product_order'
    and pg_get_function_identity_arguments(p.oid) =
      'p_buyer_id uuid, p_product_id uuid, p_variant_id uuid, p_quantity integer, p_service_area_id uuid, p_delivery_address text, p_delivery_landmark text, p_delivery_latitude double precision, p_delivery_longitude double precision, p_delivery_road_distance_km numeric';

  if v_def is null then
    raise exception 'create_delivery_product_order not found with expected signature';
  end if;

  v_old := E'begin\n if p_buyer_id is null';
  v_new := E'begin\n if coalesce(auth.jwt() ->> ''role'', '''') <> ''service_role''\n    and (auth.uid() is null or auth.uid() <> p_buyer_id) then\n   raise exception ''Authenticated buyer does not match the session'' using errcode = ''42501'';\n end if;\n\n if p_buyer_id is null';

  if position(v_old in v_def) > 0 then
    v_def := replace(v_def, v_old, v_new);
    execute v_def;
  elsif position('auth.jwt() ->> ''role''' in v_def) = 0 then
    raise exception 'Unexpected create_delivery_product_order definition';
  end if;
end;
$migration$;

revoke all on function public.accept_product_offer_with_delivery(uuid, uuid, numeric)
  from public, anon, authenticated;
revoke all on function public.create_delivery_product_order(
  uuid, uuid, uuid, integer, uuid, text, text, double precision, double precision, numeric
) from public, anon, authenticated;

grant execute on function public.accept_product_offer_with_delivery(uuid, uuid, numeric)
  to service_role;
grant execute on function public.create_delivery_product_order(
  uuid, uuid, uuid, integer, uuid, text, text, double precision, double precision, numeric
) to service_role;

comment on function public.accept_product_offer_with_delivery(uuid, uuid, numeric)
  is 'Backend-only delivery offer acceptance. Edge Function authenticates the user; the RPC enforces actor/session identity for non-service-role callers.';
comment on function public.create_delivery_product_order(
  uuid, uuid, uuid, integer, uuid, text, text, double precision, double precision, numeric
) is 'Backend-only delivery order creation. Edge Function authenticates the user; the RPC enforces buyer/session identity for non-service-role callers.';
