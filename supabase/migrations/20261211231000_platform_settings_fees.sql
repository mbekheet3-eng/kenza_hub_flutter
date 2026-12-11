-- Server-side platform settings for the two money knobs that were
-- hardcoded in three places each (SQL checkout, Edge Functions, app):
--   shipping fee      EGP 70 per shipment  (7000 cents)
--   buyer protection  8% of the agreed price, only when chosen
--
-- platform_settings is a single-row table. The values are public
-- pricing (shown at checkout before purchase), so anon/authenticated
-- may SELECT; writes are service-role/postgres only (no write policy,
-- no write grant). Changing a fee is now one UPDATE, no app release:
--   update public.platform_settings
--      set shipping_fee_cents = ..., protection_fee_percent = ...,
--          updated_at = now() where id;
--
-- Safety rails:
-- * create_delivery_product_order_checkout reads the row and falls
--   back to 7000/8 if it is missing, so behaviour is unchanged until
--   someone edits the row.
-- * The percent actually used is snapshotted on the order
--   (product_orders.protection_fee_percent). Payment Edge Functions
--   record that snapshot, so editing settings between order creation
--   and payment cannot break the payments formula check.
-- * payments CHECKs are generalised from the literal 8 to the
--   stored fee_percent (same formula shape); existing rows verified
--   compatible on TEST (31 rows) and PROD (1 row) before this file.
-- * The app reads the table with a 70/8 fallback, so it keeps
--   working on PROD before this migration is approved there.
--
-- Applied to TEST 2026-12-11. PROD: prepared only, apply after the
-- owner's explicit approval.

begin;

create table if not exists public.platform_settings (
  id boolean primary key default true check (id),
  shipping_fee_cents bigint not null default 7000
    check (shipping_fee_cents >= 0),
  protection_fee_percent integer not null default 8
    check (protection_fee_percent between 0 and 100),
  updated_at timestamptz not null default now()
);

insert into public.platform_settings (id) values (true)
on conflict (id) do nothing;

alter table public.platform_settings enable row level security;

drop policy if exists platform_settings_public_read
  on public.platform_settings;
create policy platform_settings_public_read
  on public.platform_settings
  for select to anon, authenticated
  using (true);

revoke all on public.platform_settings from public, anon, authenticated;
grant select on public.platform_settings to anon, authenticated;
grant all on public.platform_settings to service_role;

-- Snapshot of the percent used, per order.
alter table public.product_orders
  add column if not exists protection_fee_percent integer;
update public.product_orders
   set protection_fee_percent =
     case when buyer_protection_selected then 8 else 0 end
 where protection_fee_percent is null;
alter table public.product_orders
  alter column protection_fee_percent set default 0,
  alter column protection_fee_percent set not null;
alter table public.product_orders
  drop constraint if exists product_orders_protection_fee_percent_check;
alter table public.product_orders
  add constraint product_orders_protection_fee_percent_check
  check (protection_fee_percent between 0 and 100
         and (buyer_protection_selected or protection_fee_percent = 0));

-- Generalise the payments fee checks from literal 8 to stored percent.
alter table public.payments
  drop constraint if exists payments_fee_formula_check;
alter table public.payments
  add constraint payments_fee_formula_check
  check (fee_cents = case when buyer_protection_selected
    then (product_price_cents * fee_percent + 50) / 100 else 0 end);
alter table public.payments
  drop constraint if exists payments_fee_percent_check;
alter table public.payments
  add constraint payments_fee_percent_check
  check (case when buyer_protection_selected
    then fee_percent between 0 and 100 else fee_percent = 0 end);

-- Checkout: read settings, fall back to the previous constants.
create or replace function public.create_delivery_product_order_checkout(p_buyer_id uuid, p_product_id uuid, p_variant_id uuid, p_quantity integer, p_service_area_id uuid, p_delivery_address text, p_delivery_landmark text, p_delivery_latitude double precision, p_delivery_longitude double precision, p_delivery_road_distance_km numeric, p_buyer_protection_selected boolean, p_checkout_payment_method text)
 returns uuid
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_order_id uuid;
  v_price_cents bigint;
  v_fee_cents bigint;
  v_shipping_cents bigint := 7000;
  v_protection_percent integer := 8;
begin
  if p_checkout_payment_method not in ('card','wallet','instapay','cash_on_delivery') then
    raise exception 'unsupported_checkout_payment_method' using errcode='22023';
  end if;

  select s.shipping_fee_cents, s.protection_fee_percent
    into v_shipping_cents, v_protection_percent
    from public.platform_settings s
   where s.id;
  -- Missing row/settings table values keep the previous constants.
  v_shipping_cents := coalesce(v_shipping_cents, 7000);
  v_protection_percent := coalesce(v_protection_percent, 8);

  v_order_id := public.create_delivery_product_order(
    p_buyer_id, p_product_id, p_variant_id, p_quantity, p_service_area_id,
    p_delivery_address, p_delivery_landmark, p_delivery_latitude,
    p_delivery_longitude, p_delivery_road_distance_km
  );
  select round(agreed_price * 100)::bigint into v_price_cents
    from public.product_orders where id = v_order_id;
  if v_price_cents is null or v_price_cents <= 0 then
    raise exception 'invalid_order_price' using errcode='23514';
  end if;
  v_fee_cents := case when coalesce(p_buyer_protection_selected, false)
    then (v_price_cents * v_protection_percent + 50) / 100 else 0 end;
  update public.product_orders
     set fulfillment_method = 'kenza_shipping',
         checkout_payment_method = p_checkout_payment_method,
         buyer_protection_selected = coalesce(p_buyer_protection_selected, false),
         protection_fee_percent = case
           when coalesce(p_buyer_protection_selected, false)
           then v_protection_percent else 0 end,
         protection_fee_cents = v_fee_cents,
         shipping_fee_cents = v_shipping_cents,
         checkout_total_cents = v_price_cents + v_fee_cents + v_shipping_cents,
         cash_collection_status = case
           when p_checkout_payment_method = 'cash_on_delivery'
           then 'pending' else 'not_applicable' end,
         protection_status = case
           when coalesce(p_buyer_protection_selected, false)
           then 'awaiting_receipt' else 'not_selected' end
   where id = v_order_id;
  return v_order_id;
end;
$function$;

commit;
