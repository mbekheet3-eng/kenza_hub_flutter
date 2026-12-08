-- Phase A fix (TEST first): personal-pickup orders snapshotted the
-- seller's pickup address + contact phone into
-- product_orders.pickup_address_snapshot at creation time, so the buyer
-- could read them while the order was still `pending` (before the
-- seller accepted). Owner decision: pickup is agreed in chat, Kanza has
-- no role; seller contact/address must only be exposed after acceptance.
--
-- New invariant, enforced by triggers (not just the create RPC, so every
-- writer path is covered):
--   * INSERT: pickup snapshot is forced to NULL.
--   * pending / rejected / cancelled / expired: snapshot is NULL.
--   * pending -> accepted: snapshot is populated fresh from
--     seller_pickup_addresses; acceptance fails with
--     'seller_pickup_not_configured' if the seller has no pickup address.
--   * accepted / delivered / completed: the accepted snapshot is
--     preserved; direct tampering with the column is overwritten.
--   * non-pickup orders never carry a pickup snapshot.
-- Existing pre-acceptance snapshots are cleared at the end.

-- 1) Create RPC: keep the "seller must have a pickup address" check so a
--    buyer cannot create an impossible order, but store nothing.
create or replace function public.create_personal_pickup_product_order(
  p_product_id uuid,
  p_variant_id uuid default null,
  p_quantity integer default 1
)
returns uuid
language plpgsql
security definer
set search_path to ''
as $function$
declare v_order_id uuid; v_seller uuid; v_price bigint;
begin
  if auth.uid() is null then raise exception 'Authentication required' using errcode='42501'; end if;
  if p_quantity is null or p_quantity<1 or p_quantity>99 then raise exception 'invalid_quantity' using errcode='22023'; end if;
  select owner_id into v_seller from public.products where id=p_product_id and status='published';
  if not found or v_seller=auth.uid() then raise exception 'Product unavailable' using errcode='23514'; end if;
  if not exists (select 1 from public.seller_pickup_addresses where user_id=v_seller) then
    raise exception 'seller_pickup_not_configured' using errcode='P0002';
  end if;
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

revoke all on function public.create_personal_pickup_product_order(uuid, uuid, integer)
  from public, anon;
grant execute on function public.create_personal_pickup_product_order(uuid, uuid, integer)
  to authenticated, service_role;

-- 2) Insert trigger: pickup orders must not carry a delivery route
--    (unchanged) and must not carry a pickup snapshot yet (was: required).
create or replace function public.require_verified_delivery_snapshot()
returns trigger
language plpgsql
set search_path to ''
as $function$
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

-- 3) Update guard: populate on acceptance, clear before/after refusal,
--    preserve afterwards. SECURITY DEFINER so it can read
--    seller_pickup_addresses (owner-only RLS) regardless of which
--    participant performs the transition; it only ever copies the
--    order seller's own pickup address into that seller's order.
create or replace function public.guard_pickup_address_snapshot()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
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
    if v_pickup is null then
      raise exception 'seller_pickup_not_configured' using errcode='P0002';
    end if;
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

revoke all on function public.guard_pickup_address_snapshot() from public, anon, authenticated;
grant execute on function public.guard_pickup_address_snapshot() to service_role;

drop trigger if exists trg_zz_pickup_snapshot_guard on public.product_orders;
create trigger trg_zz_pickup_snapshot_guard
  before update on public.product_orders
  for each row execute function public.guard_pickup_address_snapshot();

-- 4) Clear any snapshot exposed before acceptance by the old code.
update public.product_orders
set pickup_address_snapshot = null
where pickup_address_snapshot is not null
  and (fulfillment_method is distinct from 'personal_pickup'
       or status in ('pending','rejected','cancelled','expired'));
