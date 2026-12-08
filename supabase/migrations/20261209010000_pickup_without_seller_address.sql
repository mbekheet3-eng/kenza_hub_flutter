-- Personal pickup must not require seller pickup configuration.
--
-- Owner decision: in-person pickup is agreed between buyer and seller
-- in the in-app chat; Kanza has no role in the pickup itself. The
-- previous code nevertheless raised 'seller_pickup_not_configured'
-- (P0002) in two places when the seller had no row in
-- public.seller_pickup_addresses:
--   1. create_personal_pickup_product_order (order creation), and
--   2. guard_pickup_address_snapshot (pending -> accepted).
-- That blocked pickup orders for almost every seller, including
-- sellers who had set a per-product pickup point
-- (public.product_pickup_points, set from the product form): the
-- product point is a private exact location for delivery routing and
-- was never consulted by the pickup-order path.
--
-- New invariant:
--   * A pickup order can be created and accepted whether or not the
--     seller configured a pickup address.
--   * pickup_address_snapshot stays NULL while pending / rejected /
--     cancelled / expired (unchanged privacy rule: seller address and
--     phone are exposed only after acceptance).
--   * On acceptance the snapshot is populated from
--     seller_pickup_addresses ONLY if such a row exists; otherwise it
--     stays NULL and buyer/seller agree the place in chat.
--   * product_pickup_points is deliberately NOT copied into the
--     snapshot: the product form promises that exact point is private
--     and never shown to buyers.
--   * Non-pickup orders never carry a pickup snapshot (unchanged).

-- 1) Create RPC: drop the seller-address existence check. Everything
--    else (auth, quantity, published product, not own product,
--    snapshot NULL, offline/no-protection/no-shipping-fee) is unchanged
--    from 20261208222500_defer_pickup_snapshot_until_acceptance.sql.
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

revoke all on function public.create_personal_pickup_product_order(uuid, uuid, integer)
  from public, anon;
grant execute on function public.create_personal_pickup_product_order(uuid, uuid, integer)
  to authenticated, service_role;

comment on function public.create_personal_pickup_product_order(uuid, uuid, integer)
  is 'Personal-pickup order creation. Pickup is agreed buyer/seller in chat; no seller pickup address is required and no snapshot is stored before acceptance.';

-- 2) Update guard: acceptance no longer fails when the seller has no
--    pickup address; the snapshot is then simply NULL. When an
--    address exists it is still snapshotted fresh at acceptance, and
--    an existing accepted snapshot is still preserved against
--    tampering (healed from the seller address if legacy rows lack
--    one). SECURITY DEFINER so it can read seller_pickup_addresses
--    (owner-only RLS) regardless of which participant performs the
--    transition; it only ever copies the order seller's own address.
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

revoke all on function public.guard_pickup_address_snapshot() from public, anon, authenticated;
grant execute on function public.guard_pickup_address_snapshot() to service_role;

-- Trigger itself is unchanged; re-assert it so this migration is
-- self-contained if applied to an environment missing it.
drop trigger if exists trg_zz_pickup_snapshot_guard on public.product_orders;
create trigger trg_zz_pickup_snapshot_guard
  before update on public.product_orders
  for each row execute function public.guard_pickup_address_snapshot();

-- 3) Defensive cleanup (idempotent, same rule as the previous
--    migration): no snapshot may be visible before acceptance or on
--    non-pickup orders.
update public.product_orders
set pickup_address_snapshot = null
where pickup_address_snapshot is not null
  and (fulfillment_method is distinct from 'personal_pickup'
       or status in ('pending','rejected','cancelled','expired'));
