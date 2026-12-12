-- Auction Priority-1 security hardening (approved 2026-12-12).
-- Applied to TEST first, verified, then PROD.
--
-- 1. Secret maxima/reserve: the visible price is always
--    second_max + increment. It never jumps to the reserve and is
--    never capped at the leader/challenger maximum, so neither the
--    reserve nor a spent maximum can be read off the visible price
--    or the bid history (bid rows store the visible price; the
--    maximum stays in the secret max_amount column, never returned).
--    reserve_met is a boolean derived from the leader maximum.
--    The payable price is only computed at finalize:
--    least(leader_max, greatest(visible, reserve)) when the reserve
--    is met by the leader maximum; otherwise no sale.
-- 2. pending_review auctions lock the listing exactly like active
--    ones (edit/delete/images/variants/offers/orders/bundle lines),
--    with a per-product advisory lock closing create-vs-order races.
-- 3. finalize_auction is internal only (service_role / cron).
--    Reads never finalize; bidding on a due auction just fails.
-- 4. Winner order creation is idempotent (unique index kept).
-- 5. Online/auction orders must be paid before delivered/completed.
-- 6. Accepted orders expire only while unpaid; an expired auction
--    order ends the auction as ended_unpaid. Paid orders cannot be
--    cancelled or postponed; auction orders cannot be postponed.

alter table public.product_auctions
  add column if not exists finalize_error text,
  add column if not exists finalize_failed_at timestamptz;
alter table public.product_auctions
  drop constraint if exists product_auctions_status_check;
alter table public.product_auctions
  add constraint product_auctions_status_check
  check (status in ('pending_review','active','ended_won',
                    'ended_no_sale','ended_unpaid','cancelled','rejected'));

-- Visible price may exceed a bidder maximum now (second_max +
-- increment, uncapped), so max_amount >= amount no longer holds.
do $$
declare v_name text;
begin
  for v_name in
    select conname from pg_constraint
     where conrelid = 'public.auction_bids'::regclass and contype = 'c'
       and pg_get_constraintdef(oid) like '%max_amount%'
  loop
    execute 'alter table public.auction_bids drop constraint '
      || quote_ident(v_name);
  end loop;
end $$;

-- auction_settings was reachable by client roles (default grants);
-- only security-definer functions / service role may touch it.
revoke all on public.auction_settings from public, anon, authenticated;

-- Per-product advisory lock serialising auction creation/approval
-- against order/offer/bundle inserts on the same product.
create or replace function public.auction_product_lock(p_product_id uuid)
returns void
language sql security definer
set search_path = ''
as $$
  select pg_advisory_xact_lock(
    hashtextextended('auction-product:' || p_product_id::text, 0));
$$;
revoke all on function public.auction_product_lock(uuid)
  from public, anon, authenticated;

-- Public projection: reserve_met comes from the leader maximum
-- (boolean only); settling flags a due-but-not-finalized auction.
create or replace function public.auction_public_json(
  a public.product_auctions
) returns jsonb
language sql stable security definer
set search_path = ''
as $$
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
    'starts_at', a.starts_at,
    'ends_at', a.ends_at,
    'extension_count', a.extension_count,
    'winner_id', a.winner_id,
    'winning_price', a.winning_price,
    'order_id', a.order_id,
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
$$;
revoke all on function public.auction_public_json(public.product_auctions)
  from public, anon, authenticated;

-- Idempotent winner-order creation: an existing order for the
-- auction is returned as-is; checkout fields are forced here and
-- again in the order insert trigger.
create or replace function public.create_auction_order(
  a public.product_auctions
) returns uuid
language plpgsql security definer
set search_path = ''
as $$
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
$$;
revoke all on function public.create_auction_order(public.product_auctions)
  from public, anon, authenticated;

-- Finalises one locked, due auction row. Idempotent: the status
-- predicate means a second finalize changes nothing. Payable price
-- is clamped here, never during bidding.
create or replace function public.finalize_auction_row(
  a public.product_auctions
) returns public.product_auctions
language plpgsql security definer
set search_path = ''
as $$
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
$$;
revoke all on function public.finalize_auction_row(public.product_auctions)
  from public, anon, authenticated;

-- Internal only: cron / service role settle auctions. Clients can
-- no longer trigger settlement (or probe it) by opening a page.
create or replace function public.finalize_auction(p_auction_id uuid)
returns jsonb
language plpgsql security definer
set search_path = ''
as $$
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
$$;
revoke all on function public.finalize_auction(uuid)
  from public, anon, authenticated;
grant execute on function public.finalize_auction(uuid) to service_role;

-- Cron entry point: one poison auction must not block the batch.
create or replace function public.process_ended_auctions()
returns integer
language plpgsql security definer
set search_path = ''
as $$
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
$$;
revoke all on function public.process_ended_auctions()
  from public, anon, authenticated;
grant execute on function public.process_ended_auctions() to service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    if exists (select 1 from cron.job where jobname = 'kenza-finalize-auctions') then
      perform cron.unschedule('kenza-finalize-auctions');
    end if;
    perform cron.schedule('kenza-finalize-auctions', '* * * * *',
                          'select public.process_ended_auctions()');
    if exists (select 1 from cron.job
                where jobname = 'kenza-process-pending-product-orders') then
      perform cron.unschedule('kenza-process-pending-product-orders');
    end if;
    perform cron.schedule('kenza-process-pending-product-orders',
                          '*/5 * * * *',
                          'select public.process_pending_product_orders()');
  end if;
end $$;

create or replace function public.create_product_auction(
  p_product_id uuid,
  p_starting_price numeric,
  p_reserve_price numeric default null,
  p_buy_now_price numeric default null,
  p_duration_days integer default 3,
  p_bid_increment numeric default null
) returns jsonb
language plpgsql security definer
set search_path = ''
as $$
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
$$;
revoke all on function public.create_product_auction(
  uuid, numeric, numeric, numeric, integer, numeric) from public, anon;
grant execute on function public.create_product_auction(
  uuid, numeric, numeric, numeric, integer, numeric) to authenticated;

-- Read-only: viewing never settles an auction. A due active auction
-- is returned as-is with settling=true until cron finalizes it.
-- Pending review is seller/admin only; other viewers get a minimal
-- locked marker (status only, no prices) so the client can hide
-- buy/offer actions the server would reject anyway.
create or replace function public.get_product_auction(p_product_id uuid)
returns jsonb
language plpgsql security definer
set search_path = ''
as $$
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
$$;
revoke all on function public.get_product_auction(uuid) from public;
grant execute on function public.get_product_auction(uuid)
  to anon, authenticated;

-- Bid history: visible amounts and times only. No bidder names, no
-- is_auto, never a maximum (amount is the visible price after the
-- bid, stored that way by place_auction_bid).
create or replace function public.get_auction_bids(
  p_auction_id uuid, p_limit integer default 50
) returns jsonb
language plpgsql security definer
set search_path = ''
as $$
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
$$;
revoke all on function public.get_auction_bids(uuid, integer) from public;
grant execute on function public.get_auction_bids(uuid, integer)
  to anon, authenticated;

-- Proxy bid placement, atomic under the auction row lock.
-- Visible price = second maximum + increment, uncapped and with
-- no reserve jump; the payable price is clamped at finalize.
create or replace function public.place_auction_bid(
  p_auction_id uuid, p_max_amount numeric
) returns jsonb
language plpgsql security definer
set search_path = ''
as $$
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
$$;
revoke all on function public.place_auction_bid(uuid, numeric)
  from public, anon;
grant execute on function public.place_auction_bid(uuid, numeric)
  to authenticated;

-- Buy-now: only before the first bid; a due auction just fails.
create or replace function public.buy_now_auction(p_auction_id uuid)
returns jsonb
language plpgsql security definer
set search_path = ''
as $$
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
$$;
revoke all on function public.buy_now_auction(uuid) from public, anon;
grant execute on function public.buy_now_auction(uuid) to authenticated;

-- Seller may withdraw a pending_review auction (unlocking the
-- listing) or cancel an active one before any bid.
create or replace function public.cancel_product_auction(p_auction_id uuid)
returns jsonb
language plpgsql security definer
set search_path = ''
as $$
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
$$;
revoke all on function public.cancel_product_auction(uuid)
  from public, anon;
grant execute on function public.cancel_product_auction(uuid)
  to authenticated;

-- Admin pending list: has_reserve only, never the reserve amount.
create or replace function public.admin_list_pending_auctions(
  p_limit integer default 100)
returns jsonb language plpgsql security definer set search_path = '' as $$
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
end; $$;
revoke all on function public.admin_list_pending_auctions(integer)
  from public, anon;
grant execute on function public.admin_list_pending_auctions(integer)
  to authenticated;

-- Approval revalidates the listing under lock: it may have changed
-- (or been sold/offered) while waiting for review.
create or replace function public.admin_review_auction(
  p_auction_id uuid, p_approve boolean, p_note text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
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
    perform public.auction_notify(a.seller_id, 'auction_ended',
      'تمت الموافقة على المزاد',
      'مزادك اتوافق عليه وبقى ظاهر للمشترين.', a, 'review_approved');
  else
    if nullif(trim(coalesce(p_note, '')), '') is null then
      raise exception 'auction_review_reason_required'
        using errcode = '22023';
    end if;
    update public.product_auctions set status = 'rejected',
      finalized_at = now(), reviewed_by = (select auth.uid()),
      reviewed_at = now(), review_note = trim(p_note), updated_at = now()
     where id = a.id returning * into a;
    perform public.auction_notify(a.seller_id, 'auction_ended',
      'لم تتم الموافقة على المزاد',
      'سبب الرفض: ' || trim(p_note), a, 'review_rejected');
  end if;
  return public.auction_public_json(a);
end; $$;
revoke all on function public.admin_review_auction(uuid, boolean, text)
  from public, anon;
grant execute on function public.admin_review_auction(uuid, boolean, text)
  to authenticated;

-- Listing lock for pending_review AND active auctions. System
-- fields (reserved_by_order_id, frozen_by_account, view_count,
-- search normalisation, review reason) may still move on their
-- own; the old frozen-change bypass is closed because every
-- guarded field is checked independently. Draft -> published
-- (image review) stays allowed.
create or replace function public.guard_auction_listing_product_update()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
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
$$;
revoke all on function public.guard_auction_listing_product_update()
  from public, anon, authenticated;
drop trigger if exists trg_guard_auction_listing_product_update
  on public.products;
create trigger trg_guard_auction_listing_product_update
  before update on public.products
  for each row execute function public.guard_auction_listing_product_update();

create or replace function public.guard_auction_listing_product_delete()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
begin
  if exists (select 1 from public.product_auctions
              where product_id = old.id
                and status in ('pending_review', 'active')) then
    raise exception 'auction_listing_locked' using errcode = '23514';
  end if;
  return old;
end;
$$;
revoke all on function public.guard_auction_listing_product_delete()
  from public, anon, authenticated;
drop trigger if exists trg_guard_auction_listing_product_delete
  on public.products;
create trigger trg_guard_auction_listing_product_delete
  before delete on public.products
  for each row execute function public.guard_auction_listing_product_delete();

-- Images/variants are part of the auctioned listing terms.
-- Reordering images (sort_order only) stays allowed.
create or replace function public.guard_auction_listing_image_change()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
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
$$;
revoke all on function public.guard_auction_listing_image_change()
  from public, anon, authenticated;
drop trigger if exists trg_guard_auction_listing_image_change
  on public.product_images;
create trigger trg_guard_auction_listing_image_change
  before insert or update or delete on public.product_images
  for each row execute function public.guard_auction_listing_image_change();

create or replace function public.guard_auction_listing_variant_change()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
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
$$;
revoke all on function public.guard_auction_listing_variant_change()
  from public, anon, authenticated;
drop trigger if exists trg_guard_auction_listing_variant_change
  on public.product_variants;
create trigger trg_guard_auction_listing_variant_change
  before insert or update or delete on public.product_variants
  for each row execute function public.guard_auction_listing_variant_change();

-- Offers/bundle lines on a pending or active auction listing would
-- bypass bidding; the advisory lock serialises against auction
-- creation so the check cannot race it.
create or replace function public.guard_auction_listing_offer_insert()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
begin
  perform public.auction_product_lock(new.product_id);
  if exists (select 1 from public.product_auctions
              where product_id = new.product_id
                and status in ('pending_review', 'active')) then
    raise exception 'auction_listing_use_bidding' using errcode = '23514';
  end if;
  return new;
end;
$$;
revoke all on function public.guard_auction_listing_offer_insert()
  from public, anon, authenticated;
drop trigger if exists trg_guard_auction_listing_offer_insert
  on public.product_offers;
create trigger trg_guard_auction_listing_offer_insert
  before insert on public.product_offers
  for each row execute function public.guard_auction_listing_offer_insert();

create or replace function public.guard_auction_listing_bundle_item_insert()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
begin
  perform public.auction_product_lock(new.product_id);
  if exists (select 1 from public.product_auctions
              where product_id = new.product_id
                and status in ('pending_review', 'active')) then
    raise exception 'auction_listing_use_bidding' using errcode = '23514';
  end if;
  return new;
end;
$$;
revoke all on function public.guard_auction_listing_bundle_item_insert()
  from public, anon, authenticated;
drop trigger if exists trg_guard_auction_listing_bundle_item_insert
  on public.bundle_order_items;
create trigger trg_guard_auction_listing_bundle_item_insert
  before insert on public.bundle_order_items
  for each row
  execute function public.guard_auction_listing_bundle_item_insert();

-- Payment gate: online methods (card/wallet/instapay) and every
-- auction order must be paid before delivered and before completed,
-- whatever the fulfilment method. COD keeps its cash-collected
-- completion path; offline/pickup orders are unchanged.
create or replace function public.enforce_checkout_fulfillment_payment()
returns trigger
language plpgsql
set search_path = ''
as $$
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
$$;

-- Accepted orders expire only while unpaid (a paid order never
-- expires). An expired auction order ends its auction as
-- ended_unpaid and notifies seller + winner; stock restoration is
-- the existing accepted->expired transition trigger.
create or replace function public.process_pending_product_orders()
returns void
language plpgsql security definer
set search_path = ''
as $$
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
$$;

-- Paid orders cannot be cancelled through the accepted-order path.
create or replace function public.cancel_accepted_order(
  p_order_id uuid, p_reason text, p_note text default null)
returns void
language plpgsql security definer
set search_path = ''
as $$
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
$$;

-- Postponement: never for paid orders, never for auction orders
-- (the 24h payment window is firm).
create or replace function public.request_order_postponement(
  p_order_id uuid, p_requested_until timestamptz)
returns void
language plpgsql security definer
set search_path = ''
as $$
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
$$;

create or replace function public.respond_order_postponement(
  p_order_id uuid, p_approve boolean)
returns void
language plpgsql security definer
set search_path = ''
as $$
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
$$;

-- Order insert guard: pending+active auction block under the
-- per-product advisory lock, rechecked after the product row lock;
-- auction branch forces checkout fields. Body otherwise identical
-- to the live TEST/PROD version.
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

-- Order transition guard: paid orders cannot be cancelled/expired.
-- Body otherwise identical to the live TEST/PROD version.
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
