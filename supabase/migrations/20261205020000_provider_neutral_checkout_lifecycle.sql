-- Kenza provider-neutral checkout lifecycle (candidate migration)
-- Branch: feature/provider-neutral-checkout-journey
-- REVIEW ONLY: do not apply to TEST or LIVE until CI + migration review pass.
-- Extends the installed payment schema and retains legacy Paymob columns.

begin;

alter table public.product_orders
  add column if not exists fulfillment_method text not null default 'kenza_shipping',
  add column if not exists checkout_payment_method text,
  add column if not exists buyer_protection_selected boolean not null default false,
  add column if not exists protection_fee_cents bigint not null default 0,
  add column if not exists shipping_fee_cents bigint not null default 0,
  add column if not exists checkout_total_cents bigint,
  add column if not exists payment_due_at timestamptz,
  add column if not exists payment_late_at timestamptz,
  add column if not exists seller_protection_acknowledged boolean not null default false,
  add column if not exists seller_protection_acknowledged_at timestamptz,
  add column if not exists seller_protection_policy_version text,
  add column if not exists buyer_received_at timestamptz,
  add column if not exists protection_expires_at timestamptz,
  add column if not exists protection_status text not null default 'not_selected',
  add column if not exists cash_collection_status text not null default 'not_applicable',
  add column if not exists cash_collected_at timestamptz,
  add column if not exists cash_collection_reference text,
  add column if not exists pickup_address_snapshot jsonb;

alter table public.product_orders
  drop constraint if exists product_orders_fulfillment_method_check,
  add constraint product_orders_fulfillment_method_check
    check (fulfillment_method in ('kenza_shipping','cash_on_delivery','personal_pickup')),
  drop constraint if exists product_orders_checkout_payment_method_check,
  add constraint product_orders_checkout_payment_method_check
    check (checkout_payment_method is null or checkout_payment_method in ('card','wallet','instapay','cash_on_delivery','offline')),
  drop constraint if exists product_orders_protection_fee_check,
  add constraint product_orders_protection_fee_check
    check ((buyer_protection_selected and protection_fee_cents >= 0) or (not buyer_protection_selected and protection_fee_cents = 0)),
  drop constraint if exists product_orders_protection_status_check,
  add constraint product_orders_protection_status_check
    check (protection_status in ('not_selected','awaiting_receipt','active','expired','disputed','resolved_buyer','resolved_seller')),
  drop constraint if exists product_orders_cash_collection_status_check,
  add constraint product_orders_cash_collection_status_check
    check (cash_collection_status in ('not_applicable','pending','collected','failed'));

alter table public.product_orders alter column shipping_fee_cents set default 7000;

comment on column public.product_orders.buyer_protection_selected is
  'Buyer explicitly opts into optional 8% protection; never preselected.';
comment on column public.product_orders.payment_due_at is
  '24-hour buyer payment deadline, set when seller accepts.';
comment on column public.product_orders.protection_expires_at is
  '48 hours after buyer confirmation of receipt when protection was selected.';
comment on column public.product_orders.seller_protection_acknowledged_at is
  'Timestamp proving seller explicitly acknowledged the protection policy before accepting.';

alter table public.payments
  add column if not exists provider text not null default 'paymob',
  add column if not exists provider_order_id text,
  add column if not exists provider_payment_intent_id text,
  add column if not exists provider_integration_id text,
  add column if not exists provider_transaction_id text,
  add column if not exists buyer_protection_selected boolean not null default true;

update public.payments
set provider='paymob',
    provider_order_id=coalesce(provider_order_id,paymob_order_id::text),
    provider_payment_intent_id=coalesce(provider_payment_intent_id,paymob_intention_id),
    provider_integration_id=coalesce(provider_integration_id,integration_id::text),
    provider_transaction_id=coalesce(provider_transaction_id,paymob_transaction_id::text),
    buyer_protection_selected=(fee_cents>0)
where provider='paymob';

alter table public.payments
  drop constraint if exists payments_creation_ids_check,
  add constraint payments_creation_ids_check check (
    (creation_state='confirmed' and provider_payment_intent_id is not null
      and provider_order_id is not null and provider_integration_id is not null)
    or (creation_state<>'confirmed' and provider_payment_intent_id is null
      and provider_order_id is null and provider_integration_id is null)
  ),
  drop constraint if exists payments_provider_check,
  add constraint payments_provider_check check (provider in ('paymob','kashier')),
  drop constraint if exists payments_method_check,
  add constraint payments_method_check check (payment_method in ('card','wallet','instapay')),
  drop constraint if exists payments_fee_formula_check,
  add constraint payments_fee_formula_check check (
    fee_cents=case when buyer_protection_selected
      then (product_price_cents*8+50)/100 else 0 end
  ),
  drop constraint if exists payments_fee_percent_check,
  add constraint payments_fee_percent_check check (
    fee_percent=case when buyer_protection_selected then 8 else 0 end
  ),
  drop constraint if exists payments_transaction_id_consistency_check,
  add constraint payments_transaction_id_consistency_check check (
    (status in ('paid','authorized','refund_required','void_required','refunded','voided') and provider_transaction_id is not null)
    or (status='pending' and provider_transaction_id is null)
    or (status in ('failed','expired'))
  ),
  drop constraint if exists payments_delivery_fee_phase1_check,
  drop constraint if exists payments_delivery_fee_pilot_check;

create unique index if not exists payments_provider_transaction_unique
  on public.payments(provider,provider_transaction_id)
  where provider_transaction_id is not null;
create index if not exists payments_provider_order_lookup
  on public.payments(provider,provider_order_id)
  where provider_order_id is not null;

comment on column public.payments.provider is 'Provider adapter key; marketplace lifecycle is provider-neutral.';
comment on column public.payments.buyer_protection_selected is 'Snapshot of buyer opt-in; 8% fee only when true.';

create table if not exists public.payment_webhook_events (
  id uuid primary key default gen_random_uuid(),
  provider text not null check (provider in ('paymob','kashier')),
  event_id text,
  provider_transaction_id text,
  provider_order_id text,
  event_kind text not null,
  payload_hash text not null,
  payload jsonb not null,
  received_at timestamptz not null default now(),
  processing_outcome text not null default 'pending'
    check (processing_outcome in ('pending','applied','duplicate_ignored','failed','needs_review')),
  processed_at timestamptz,
  constraint payment_webhook_events_event_id_unique unique (provider,event_id)
);
create index if not exists payment_webhook_events_provider_delivery_lookup
  on public.payment_webhook_events(provider,provider_transaction_id,event_kind,payload_hash);
create index if not exists payment_webhook_events_provider_received_idx
  on public.payment_webhook_events(provider,received_at desc);

create or replace function public.prevent_payment_webhook_event_raw_change()
returns trigger language plpgsql set search_path='' as $function$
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
revoke execute on function public.prevent_payment_webhook_event_raw_change() from public,anon,authenticated;
drop trigger if exists trg_payment_webhook_events_immutable on public.payment_webhook_events;
create trigger trg_payment_webhook_events_immutable
before update or delete on public.payment_webhook_events
for each row execute function public.prevent_payment_webhook_event_raw_change();
alter table public.payment_webhook_events enable row level security;
revoke all on public.payment_webhook_events from public,anon,authenticated;
grant select,insert,update(processing_outcome,processed_at) on public.payment_webhook_events to service_role;

create table if not exists public.buyer_protection_claims (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.product_orders(id) on delete restrict,
  buyer_id uuid not null references auth.users(id) on delete restrict,
  seller_id uuid not null references auth.users(id) on delete restrict,
  reason text not null check (reason in ('not_as_photographed','quality_mismatch','agreement_mismatch','other')),
  description text not null check (length(trim(description)) between 10 and 4000),
  evidence_paths text[] not null default '{}',
  status text not null default 'open' check (status in ('open','under_review','upheld','rejected','resolved')),
  seller_fault_confirmed boolean,
  return_shipping_fee_cents bigint not null default 0 check (return_shipping_fee_cents>=0),
  return_shipping_payer text check (return_shipping_payer in ('seller','buyer','kenza','not_applicable')),
  resolution_note text,
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  constraint buyer_protection_claims_one_per_order unique(order_id)
);
create index if not exists buyer_protection_claims_seller_idx
  on public.buyer_protection_claims(seller_id,created_at desc);

create table if not exists public.seller_settlements (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.product_orders(id) on delete restrict,
  seller_id uuid not null references auth.users(id) on delete restrict,
  amount_cents bigint not null check(amount_cents>=0),
  currency text not null default 'EGP' check(currency='EGP'),
  status text not null default 'on_hold' check(status in ('on_hold','eligible','processing','paid','failed','cancelled')),
  eligible_at timestamptz,
  paid_at timestamptz,
  provider_transfer_reference text,
  last_error text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists seller_settlements_seller_status_idx
  on public.seller_settlements(seller_id,status,eligible_at);

alter table public.buyer_protection_claims enable row level security;
revoke all on public.buyer_protection_claims from public,anon;
grant select,insert on public.buyer_protection_claims to authenticated;
grant select,insert,update on public.buyer_protection_claims to service_role;
drop policy if exists "Order participants can read protection claims" on public.buyer_protection_claims;
drop policy if exists "Buyer can open protection claim during active window" on public.buyer_protection_claims;
create policy "Order participants can read protection claims"
  on public.buyer_protection_claims for select to authenticated
  using ((select auth.uid())=buyer_id or (select auth.uid())=seller_id);
create policy "Buyer can open protection claim during active window"
  on public.buyer_protection_claims for insert to authenticated
  with check (
    (select auth.uid())=buyer_id
    and exists (
      select 1 from public.product_orders o
      where o.id=order_id and o.buyer_id=buyer_id and o.seller_id=seller_id
        and o.buyer_protection_selected=true and o.protection_status='active'
        and o.protection_expires_at>=now() and o.status='completed'
    )
  );

alter table public.seller_settlements enable row level security;
revoke all on public.seller_settlements from public,anon,authenticated;
grant select,insert,update on public.seller_settlements to service_role;

create or replace function public.hold_settlement_for_protection_claim()
returns trigger language plpgsql security definer set search_path='' as $function$
begin
  update public.product_orders set protection_status='disputed',updated_at=now()
   where id=new.order_id and buyer_protection_selected=true and protection_status='active';
  update public.seller_settlements set status='on_hold',updated_at=now()
   where order_id=new.order_id and status in ('on_hold','eligible','processing');
  return new;
end;
$function$;
revoke execute on function public.hold_settlement_for_protection_claim() from public,anon,authenticated;
drop trigger if exists trg_hold_settlement_for_protection_claim on public.buyer_protection_claims;
create trigger trg_hold_settlement_for_protection_claim
after insert on public.buyer_protection_claims
for each row execute function public.hold_settlement_for_protection_claim();

create or replace function public.require_verified_delivery_snapshot()
returns trigger language plpgsql set search_path='' as $function$
begin
  if new.fulfillment_method='personal_pickup' then
    if new.delivery_service_area_id is not null or new.delivery_address is not null
       or new.delivery_latitude is not null or new.delivery_longitude is not null
       or new.delivery_road_distance_km is not null then
      raise exception 'Personal pickup orders must not carry a delivery route' using errcode='23514';
    end if;
    if new.pickup_address_snapshot is null then
      raise exception 'Seller pickup address snapshot is required' using errcode='23514';
    end if;
    return new;
  end if;
  if current_setting('kenza.delivery_verified',true) is distinct from 'true' then
    raise exception 'Delivery coverage must be verified by Kenza before creating an order' using errcode='42501';
  end if;
  if new.delivery_service_area_id is null or new.delivery_address is null
     or new.delivery_latitude is null or new.delivery_longitude is null
     or new.delivery_road_distance_km is null then
    raise exception 'Delivery address and verified route are required' using errcode='23514';
  end if;
  return new;
end;
$function$;

create or replace function public.apply_checkout_order_lifecycle()
returns trigger language plpgsql set search_path='' as $function$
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
revoke execute on function public.apply_checkout_order_lifecycle() from public,anon,authenticated;
drop trigger if exists trg_10_apply_checkout_order_lifecycle on public.product_orders;
create trigger trg_10_apply_checkout_order_lifecycle
before update on public.product_orders
for each row execute function public.apply_checkout_order_lifecycle();

create or replace function public.accept_protected_product_order(
  p_order_id uuid,
  p_policy_version text default 'buyer-protection-v1'
) returns void language plpgsql security definer set search_path='' as $function$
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
revoke all on function public.accept_protected_product_order(uuid,text) from public,anon;
grant execute on function public.accept_protected_product_order(uuid,text) to authenticated;

-- Personal pickup is an offline, unprotected order. The buyer can read the
-- seller's private pickup details only in this authenticated purchase flow.
create or replace function public.get_seller_pickup_address_for_product(p_product_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $function$
declare v_seller uuid; v_result jsonb;
begin
  if auth.uid() is null then raise exception 'Authentication required' using errcode='42501'; end if;
  select owner_id into v_seller from public.products where id=p_product_id and status='published';
  if not found or v_seller=auth.uid() then raise exception 'Product unavailable for pickup' using errcode='42501'; end if;
  select jsonb_build_object(
    'address',address,'landmark',landmark,'contact_phone',contact_phone,
    'pickup_instructions',pickup_instructions,'latitude',latitude,'longitude',longitude
  ) into v_result from public.seller_pickup_addresses where user_id=v_seller;
  if v_result is null then raise exception 'seller_pickup_not_configured' using errcode='P0002'; end if;
  return v_result;
end;
$function$;
revoke all on function public.get_seller_pickup_address_for_product(uuid) from public,anon;
grant execute on function public.get_seller_pickup_address_for_product(uuid) to authenticated;

create or replace function public.create_personal_pickup_product_order(
  p_product_id uuid,p_variant_id uuid default null,p_quantity integer default 1
) returns uuid language plpgsql security definer set search_path='' as $function$
declare v_order_id uuid; v_seller uuid; v_pickup jsonb; v_price bigint;
begin
  if auth.uid() is null then raise exception 'Authentication required' using errcode='42501'; end if;
  if p_quantity is null or p_quantity<1 or p_quantity>99 then raise exception 'invalid_quantity' using errcode='22023'; end if;
  select owner_id into v_seller from public.products where id=p_product_id and status='published';
  if not found or v_seller=auth.uid() then raise exception 'Product unavailable' using errcode='23514'; end if;
  select jsonb_build_object(
    'address',address,'landmark',landmark,'contact_phone',contact_phone,
    'pickup_instructions',pickup_instructions,'latitude',latitude,'longitude',longitude
  ) into v_pickup from public.seller_pickup_addresses where user_id=v_seller;
  if v_pickup is null then raise exception 'seller_pickup_not_configured' using errcode='P0002'; end if;
  insert into public.product_orders(
    product_id,variant_id,quantity,fulfillment_method,checkout_payment_method,
    buyer_protection_selected,protection_fee_cents,shipping_fee_cents,
    pickup_address_snapshot,protection_status,cash_collection_status
  ) values (
    p_product_id,p_variant_id,p_quantity,'personal_pickup','offline',
    false,0,0,v_pickup,'not_selected','not_applicable'
  ) returning id into v_order_id;
  select round(agreed_price*100)::bigint into v_price from public.product_orders where id=v_order_id;
  update public.product_orders set checkout_total_cents=v_price where id=v_order_id;
  return v_order_id;
end;
$function$;
revoke all on function public.create_personal_pickup_product_order(uuid,uuid,integer) from public,anon;
grant execute on function public.create_personal_pickup_product_order(uuid,uuid,integer) to authenticated;

-- Courier/Wasilha integration calls this only after authenticated cash collection.
create or replace function public.confirm_cash_on_delivery_collection(
  p_order_id uuid,p_collected boolean,p_collection_reference text default null
) returns void language plpgsql security definer set search_path='' as $function$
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
revoke all on function public.confirm_cash_on_delivery_collection(uuid,boolean,text) from public,anon,authenticated;
grant execute on function public.confirm_cash_on_delivery_collection(uuid,boolean,text) to service_role;

create or replace function public.create_seller_settlement_on_receipt()
returns trigger language plpgsql security definer set search_path='' as $function$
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
revoke execute on function public.create_seller_settlement_on_receipt() from public,anon,authenticated;
drop trigger if exists trg_create_seller_settlement_on_receipt on public.product_orders;
create trigger trg_create_seller_settlement_on_receipt
after update on public.product_orders
for each row execute function public.create_seller_settlement_on_receipt();

create or replace function public.process_expired_buyer_protection_windows()
returns integer language plpgsql security definer set search_path='' as $function$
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
revoke execute on function public.process_expired_buyer_protection_windows() from public,anon,authenticated;
grant execute on function public.process_expired_buyer_protection_windows() to service_role;

comment on table public.buyer_protection_claims is 'Claims opened during the 48-hour protection window; open claims hold seller settlement.';
comment on table public.seller_settlements is 'Provider-neutral seller settlement ledger; eligible does not mean money was transferred.';


-- Snapshot buyer opt-in and pilot shipping at order creation. The client only
-- sends choices; prices and totals are calculated from the accepted listing.
create or replace function public.create_delivery_product_order_checkout(
  p_buyer_id uuid,p_product_id uuid,p_variant_id uuid,p_quantity integer,
  p_service_area_id uuid,p_delivery_address text,p_delivery_landmark text,
  p_delivery_latitude double precision,p_delivery_longitude double precision,
  p_delivery_road_distance_km numeric,p_buyer_protection_selected boolean,
  p_checkout_payment_method text
) returns uuid language plpgsql security definer set search_path='' as $function$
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
revoke all on function public.create_delivery_product_order_checkout(uuid,uuid,uuid,integer,uuid,text,text,double precision,double precision,numeric,boolean,text) from public,anon,authenticated;
grant execute on function public.create_delivery_product_order_checkout(uuid,uuid,uuid,integer,uuid,text,text,double precision,double precision,numeric,boolean,text) to service_role;

-- A staff-only resolution action. A seller-fault finding blocks payout and
-- marks the provider payment for refund review; it never pretends a refund ran.
create or replace function public.resolve_buyer_protection_claim(
  p_claim_id uuid,p_upheld boolean,p_return_shipping_fee_cents bigint default 0,
  p_resolution_note text default null
) returns void language plpgsql security definer set search_path='' as $function$
declare v_claim public.buyer_protection_claims%rowtype;
begin
  if coalesce(auth.role(),'')<>'service_role' then
    raise exception 'service_role_required' using errcode='42501';
  end if;
  select * into v_claim from public.buyer_protection_claims where id=p_claim_id for update;
  if not found then raise exception 'claim_not_found' using errcode='P0002'; end if;
  if v_claim.status not in ('open','under_review') then
    raise exception 'claim_already_resolved' using errcode='23514';
  end if;
  if p_return_shipping_fee_cents is null or p_return_shipping_fee_cents<0 then
    raise exception 'invalid_return_shipping_fee' using errcode='22023';
  end if;
  update public.buyer_protection_claims set
    status=case when p_upheld then 'upheld' else 'rejected' end,
    seller_fault_confirmed=p_upheld,
    return_shipping_fee_cents=p_return_shipping_fee_cents,
    return_shipping_payer=case when p_upheld then 'seller' else 'not_applicable' end,
    resolution_note=nullif(trim(p_resolution_note),''),
    resolved_at=now()
  where id=p_claim_id;
  if p_upheld then
    update public.product_orders set
      protection_status='resolved_buyer',admin_review_required=true,
      admin_review_reason='Buyer protection claim upheld; provider refund must be reviewed',
      updated_at=now()
    where id=v_claim.order_id;
    update public.seller_settlements set status='cancelled',updated_at=now()
    where order_id=v_claim.order_id and status<>'paid';
    update public.payments set status='refund_required',
      last_error='Buyer protection claim upheld; refund action required'
    where order_id=v_claim.order_id and status='paid';
  else
    update public.product_orders set protection_status='resolved_seller',updated_at=now()
    where id=v_claim.order_id;
    update public.seller_settlements set status='eligible',
      eligible_at=coalesce(eligible_at,now()),updated_at=now()
    where order_id=v_claim.order_id and status='on_hold';
  end if;
end;
$function$;
revoke all on function public.resolve_buyer_protection_claim(uuid,boolean,bigint,text) from public,anon,authenticated;
grant execute on function public.resolve_buyer_protection_claim(uuid,boolean,bigint,text) to service_role;

-- Schedule expiry processing when pg_cron is available in the project.
do $schedule$
begin
  if exists(select 1 from pg_extension where extname='pg_cron') then
    execute $sql$select cron.schedule('kenza-release-expired-protection','*/5 * * * *','select public.process_expired_buyer_protection_windows()')$sql$;
  end if;
end;
$schedule$;

commit;
