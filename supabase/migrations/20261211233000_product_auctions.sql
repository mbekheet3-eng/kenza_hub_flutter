-- eBay-style ascending auctions for Kanza (trial).
-- Applied to TEST first; PROD needs the owner's explicit approval for
-- this migration plus flipping Remote Config 'auctionsEnabled'
-- (default off). Until then the client hides every auction entry
-- point and degrades gracefully where these tables are absent.
--
-- Design notes:
-- * One auction row per listing attempt; at most one ACTIVE auction
--   per product. The product keeps its normal row (title, condition,
--   audience, images); the create form sets products.price to
--   the starting price so listing cards stay correct.
-- * reserve_price and the leader's proxy maximum (current_max_bid,
--   auction_bids.max_amount) are secrets: client roles get NO direct
--   table access. Everything goes through SECURITY DEFINER RPCs that
--   return a public projection (has_reserve / reserve_met only).
-- * Bidding is proxy (auto-bid): the buyer enters a maximum, the
--   visible price is the minimum needed to stay ahead.
-- * A bid inside the last 2 minutes extends the end by 2 minutes
--   (anti-sniping). Buy-now is available only before the first bid.
-- * Winning creates a normal product_orders row (source_auction_id)
--   already accepted: the auction win replaces seller acceptance,
--   stock is decremented by the existing transition trigger, and
--   payment is due within 24 hours (checkout_payment_method 'card'
--   lifecycle). Fulfilment starts as personal_pickup/offline-safe:
--   delivery/protection are arranged afterwards; the agreed price
--   is final, protection stays optional 8%, shipping by distance.
-- * While an auction is active, normal orders and offers on the
--   product are rejected server-side so the listing cannot be sold
--   twice at the starting price.

create table if not exists public.product_auctions (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete cascade,
  seller_id uuid not null references auth.users(id) on delete cascade,
  starting_price numeric(12,2) not null check (starting_price > 0),
  reserve_price numeric(12,2) check (reserve_price is null or reserve_price >= starting_price),
  buy_now_price numeric(12,2) check (
    buy_now_price is null
    or (buy_now_price > starting_price
        and (reserve_price is null or buy_now_price >= reserve_price))
  ),
  -- Optional seller-chosen fixed increment; null = eBay-style tiers
  -- from public.auction_bid_increment().
  bid_increment numeric(12,2) check (bid_increment is null or bid_increment > 0),
  current_price numeric(12,2),
  current_bidder_id uuid references auth.users(id) on delete set null,
  current_max_bid numeric(12,2),
  bid_count integer not null default 0 check (bid_count >= 0),
  status text not null default 'active'
    check (status in ('active','ended_won','ended_no_sale','cancelled')),
  starts_at timestamptz not null default now(),
  ends_at timestamptz not null,
  extension_count integer not null default 0 check (extension_count >= 0),
  winner_id uuid references auth.users(id) on delete set null,
  winning_price numeric(12,2) check (winning_price is null or winning_price > 0),
  order_id uuid references public.product_orders(id) on delete set null,
  finalized_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ends_at > starts_at),
  check (status <> 'ended_won' or (winner_id is not null and winning_price is not null))
);
create unique index if not exists product_auctions_one_active_per_product
  on public.product_auctions (product_id) where status = 'active';
create index if not exists product_auctions_status_ends_idx
  on public.product_auctions (status, ends_at);
create index if not exists product_auctions_product_created_idx
  on public.product_auctions (product_id, created_at desc);
create index if not exists product_auctions_seller_idx
  on public.product_auctions (seller_id, created_at desc);

create table if not exists public.auction_bids (
  id uuid primary key default gen_random_uuid(),
  auction_id uuid not null references public.product_auctions(id) on delete cascade,
  bidder_id uuid not null references auth.users(id) on delete cascade,
  -- Visible bid amount after proxy resolution.
  amount numeric(12,2) not null check (amount > 0),
  -- The bidder's hidden proxy maximum at the time of this row.
  max_amount numeric(12,2) not null check (max_amount >= amount),
  is_auto boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists auction_bids_auction_created_idx
  on public.auction_bids (auction_id, created_at desc);
create index if not exists auction_bids_bidder_idx
  on public.auction_bids (bidder_id, created_at desc);

create table if not exists public.auction_watches (
  user_id uuid not null references auth.users(id) on delete cascade,
  auction_id uuid not null references public.product_auctions(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, auction_id)
);
create index if not exists auction_watches_auction_idx
  on public.auction_watches (auction_id);

alter table public.product_orders
  add column if not exists source_auction_id uuid
    references public.product_auctions(id) on delete set null;
create unique index if not exists product_orders_one_per_auction
  on public.product_orders (source_auction_id)
  where source_auction_id is not null;

alter table public.product_auctions enable row level security;
alter table public.auction_bids enable row level security;
alter table public.auction_watches enable row level security;
-- No client policies on auctions/bids: reserve and proxy maxima must
-- never be readable. RPCs below are the only door.
revoke all on public.product_auctions from public, anon, authenticated;
revoke all on public.auction_bids from public, anon, authenticated;
drop policy if exists "Users manage their own auction watches"
  on public.auction_watches;
create policy "Users manage their own auction watches"
  on public.auction_watches for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
revoke all on public.auction_watches from public, anon;
grant select, insert, delete on public.auction_watches to authenticated;

-- Notification types for auctions, appended to whatever list this
-- environment already has (never replace it with a stale copy).
do $$
declare
  v_def text;
  v_inner text;
begin
  select pg_get_constraintdef(oid) into v_def
    from pg_constraint
   where conrelid = 'public.notifications'::regclass
     and conname = 'notifications_type_check';
  if v_def is not null and v_def not like '%auction_outbid%' then
    v_inner := substring(v_def from 'ARRAY\[(.*)\]');
    if v_inner is null then
      raise exception 'notifications_type_check shape not recognised: %', v_def;
    end if;
    execute 'alter table public.notifications '
      || 'drop constraint notifications_type_check';
    execute 'alter table public.notifications '
      || 'add constraint notifications_type_check check (type = any (array['
      || v_inner
      || ', ''auction_outbid''::text, ''auction_won''::text'
      || ', ''auction_sold''::text, ''auction_lost''::text'
      || ', ''auction_no_sale''::text, ''auction_ended''::text]))';
  end if;
end $$;

-- eBay-style increment tiers (EGP), unless the seller fixed one.
create or replace function public.auction_bid_increment(
  p_price numeric, p_custom numeric default null
) returns numeric
language sql immutable
set search_path = ''
as $$
  select case
    when p_custom is not null and p_custom > 0 then p_custom
    when coalesce(p_price, 0) < 100 then 5
    when p_price < 500 then 10
    when p_price < 1000 then 25
    when p_price < 5000 then 50
    when p_price < 10000 then 100
    else 250
  end;
$$;
revoke all on function public.auction_bid_increment(numeric, numeric)
  from public, anon, authenticated;

-- Public projection: never includes reserve_price or any proxy max,
-- except the caller's own maximum (my_max_bid) for their own view.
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
      a.status = 'active' and a.bid_count = 0 and a.buy_now_price is not null,
    'has_reserve', a.reserve_price is not null,
    'reserve_met',
      a.reserve_price is null
      or (a.current_price is not null and a.current_price >= a.reserve_price),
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

-- Audience gate shared by read/bid paths: mirrors the products RLS
-- (owner always; restricted listings only for the matching gender).
create or replace function public.auction_viewer_allowed(p_product_id uuid)
returns boolean
language sql stable security definer
set search_path = ''
as $$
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
$$;
revoke all on function public.auction_viewer_allowed(uuid)
  from public, anon, authenticated;

create or replace function public.auction_notify(
  p_user_id uuid, p_type text, p_title text, p_body text,
  p_auction public.product_auctions, p_event_suffix text
) returns void
language sql security definer
set search_path = ''
as $$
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
$$;
revoke all on function public.auction_notify(uuid, text, text, text,
                                             public.product_auctions, text)
  from public, anon, authenticated;

-- Creates the winner's order and accepts it in the same transaction.
-- Caller must already have set the auction to ended_won with winner
-- and winning_price (the order insert trigger verifies exactly that).
create or replace function public.create_auction_order(
  a public.product_auctions
) returns uuid
language plpgsql security definer
set search_path = ''
as $$
declare
  v_order_id uuid;
begin
  insert into public.product_orders (
    product_id, quantity, fulfillment_method, checkout_payment_method,
    buyer_protection_selected, protection_fee_cents, shipping_fee_cents,
    checkout_total_cents, pickup_address_snapshot, protection_status,
    cash_collection_status, source_auction_id, buyer_note
  ) values (
    a.product_id, 1, 'personal_pickup', 'card',
    false, 0, 0,
    round(a.winning_price * 100)::bigint, null, 'not_selected',
    'not_applicable', a.id, 'طلب مزاد كنزا'
  ) returning id into v_order_id;
  -- Auction win replaces seller acceptance (accept-first satisfied);
  -- this transition decrements stock, sets the 24h hold and, for
  -- card payment, payment_due_at = now + 24 hours.
  update public.product_orders set status = 'accepted' where id = v_order_id;
  update public.product_auctions
     set order_id = v_order_id, updated_at = now()
   where id = a.id;
  return v_order_id;
end;
$$;
revoke all on function public.create_auction_order(public.product_auctions)
  from public, anon, authenticated;

-- Finalises one locked, due auction row. Idempotent: a row that is
-- not active any more is returned untouched.
create or replace function public.finalize_auction_row(
  a public.product_auctions
) returns public.product_auctions
language plpgsql security definer
set search_path = ''
as $$
declare
  v_title text;
  v_recipient uuid;
begin
  if a.status <> 'active' or a.ends_at > now() then
    return a;
  end if;
  select title into v_title from public.products where id = a.product_id;

  if a.current_bidder_id is not null
     and (a.reserve_price is null or a.current_price >= a.reserve_price) then
    update public.product_auctions
       set status = 'ended_won', winner_id = a.current_bidder_id,
           winning_price = a.current_price, finalized_at = now(),
           updated_at = now()
     where id = a.id
     returning * into a;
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
       set status = 'ended_no_sale', finalized_at = now(), updated_at = now()
     where id = a.id
     returning * into a;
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

  -- Watchers who neither bid nor sold get one neutral ending note.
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

-- Public finalize: any viewer opening an ended auction settles it,
-- so the result never waits for cron. Safe to call repeatedly.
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
revoke all on function public.finalize_auction(uuid) from public;
grant execute on function public.finalize_auction(uuid) to anon, authenticated;

-- Cron entry point (scheduled below when pg_cron is available).
create or replace function public.process_ended_auctions()
returns integer
language plpgsql security definer
set search_path = ''
as $$
declare
  a public.product_auctions%rowtype;
  v_count integer := 0;
begin
  for a in
    select * from public.product_auctions
     where status = 'active' and ends_at <= now()
     order by ends_at
     limit 100
     for update skip locked
  loop
    perform public.finalize_auction_row(a);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;
revoke all on function public.process_ended_auctions()
  from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    if exists (select 1 from cron.job where jobname = 'kenza-finalize-auctions') then
      perform cron.unschedule('kenza-finalize-auctions');
    end if;
    perform cron.schedule('kenza-finalize-auctions', '* * * * *',
                          'select public.process_ended_auctions()');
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
                  where id = v_uid and account_status = 'active') then
    raise exception 'auction_account_not_active' using errcode = '42501';
  end if;

  select * into v_product from public.products
   where id = p_product_id for update;
  if not found or v_product.owner_id <> v_uid then
    raise exception 'auction_not_your_product' using errcode = '42501';
  end if;
  -- Draft is allowed: a fresh listing may still be in image review.
  -- Bids stay blocked until the product is actually published.
  if v_product.status not in ('published', 'draft') then
    raise exception 'auction_listing_unavailable' using errcode = '23514';
  end if;
  if v_product.has_variants or v_product.quantity <> 1 then
    raise exception 'auction_single_item_only' using errcode = '23514';
  end if;
  if exists (select 1 from public.product_auctions
              where product_id = p_product_id and status = 'active') then
    raise exception 'auction_already_active' using errcode = '23505';
  end if;
  if exists (select 1 from public.product_orders
              where product_id = p_product_id
                and status in ('pending', 'accepted', 'delivered')) then
    raise exception 'auction_product_has_active_order' using errcode = '23514';
  end if;

  -- Deliberately do NOT rewrite products.price: a price change on a
  -- published listing sends it back to draft for image re-review
  -- (guard_product_publication_with_moderation), which would strand
  -- the auction. The create form sets the listing price to the
  -- starting price, so cards stay correct for new auction listings;
  -- the auction panel is authoritative for converted listings.

  insert into public.product_auctions (
    product_id, seller_id, starting_price, reserve_price, buy_now_price,
    bid_increment, starts_at, ends_at
  ) values (
    p_product_id, v_uid, p_starting_price, p_reserve_price, p_buy_now_price,
    p_bid_increment, now(), now() + make_interval(days => p_duration_days)
  ) returning * into a;
  return public.auction_public_json(a);
end;
$$;
revoke all on function public.create_product_auction(
  uuid, numeric, numeric, numeric, integer, numeric) from public, anon;
grant execute on function public.create_product_auction(
  uuid, numeric, numeric, numeric, integer, numeric) to authenticated;

-- Latest auction for a product (active or most recent ended), or
-- null. Viewing an auction past its end settles it first.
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
   order by (status = 'active') desc, created_at desc
   limit 1
   for update;
  if not found then
    return null;
  end if;
  a := public.finalize_auction_row(a);
  return public.auction_public_json(a);
end;
$$;
revoke all on function public.get_product_auction(uuid) from public;
grant execute on function public.get_product_auction(uuid)
  to anon, authenticated;

-- Visible bid history: amounts and first names only, never maxima.
create or replace function public.get_auction_bids(
  p_auction_id uuid, p_limit integer default 50
) returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v_product_id uuid;
  v_result jsonb;
begin
  select product_id into v_product_id from public.product_auctions
   where id = p_auction_id;
  if v_product_id is null
     or not public.auction_viewer_allowed(v_product_id) then
    return '[]'::jsonb;
  end if;
  select coalesce(jsonb_agg(row_to_json(t)::jsonb order by t.created_at desc),
                  '[]'::jsonb)
    into v_result
    from (
      select b.amount, b.is_auto, b.created_at,
             b.bidder_id = (select auth.uid()) as is_mine,
             coalesce(m.first_name, 'عضو كنزا') as bidder_first_name
        from public.auction_bids b
        left join public.member_public_profiles m on m.id = b.bidder_id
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
  if p_max_amount is null or p_max_amount <= 0 then
    raise exception 'auction_invalid_bid' using errcode = '22023';
  end if;
  select * into a from public.product_auctions
   where id = p_auction_id for update;
  if not found then
    raise exception 'auction_not_found' using errcode = 'P0002';
  end if;
  if a.status = 'active' and a.ends_at <= now() then
    perform public.finalize_auction_row(a);
    raise exception 'auction_ended' using errcode = '23514';
  end if;
  if a.status <> 'active' then
    raise exception 'auction_ended' using errcode = '23514';
  end if;
  if a.seller_id = v_uid then
    raise exception 'auction_own_listing' using errcode = '23514';
  end if;
  select * into v_product from public.products where id = a.product_id;
  if v_product.status <> 'published' then
    raise exception 'auction_listing_unavailable' using errcode = '23514';
  end if;
  if not public.auction_viewer_allowed(a.product_id) then
    raise exception 'auction_audience_restricted' using errcode = '42501';
  end if;
  if not exists (select 1 from public.profiles
                  where id = v_uid and account_status = 'active') then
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
    -- First bid: visible price is the starting price, jumping to
    -- the reserve when the maximum already meets it (eBay rule).
    v_price := case when a.reserve_price is not null
                         and p_max_amount >= a.reserve_price
                    then a.reserve_price else a.starting_price end;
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
    -- Challenger takes the lead at the minimum needed to stay ahead.
    v_price := least(p_max_amount,
                     a.current_max_bid
                       + public.auction_bid_increment(a.current_max_bid,
                                                      a.bid_increment));
    if a.reserve_price is not null and v_price < a.reserve_price
       and p_max_amount >= a.reserve_price then
      v_price := a.reserve_price;
    end if;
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
    -- Incumbent proxy defends: price rises to challenger max plus
    -- one increment, capped at the leader maximum (ties keep the
    -- earlier leader). Challenger max is revealed in history, as on
    -- eBay, because it was fully spent.
    v_price := least(a.current_max_bid,
                     p_max_amount
                       + public.auction_bid_increment(p_max_amount,
                                                      a.bid_increment));
    insert into public.auction_bids (auction_id, bidder_id, amount, max_amount)
    values (a.id, v_uid, p_max_amount, p_max_amount);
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

-- Buy-now: only before the first bid; ends the auction immediately
-- and creates the accepted winner order at the buy-now price.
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
    perform public.finalize_auction_row(a);
    raise exception 'auction_ended' using errcode = '23514';
  end if;
  if a.status <> 'active' or a.buy_now_price is null or a.bid_count > 0 then
    raise exception 'auction_buy_now_unavailable' using errcode = '23514';
  end if;
  if a.seller_id = v_uid then
    raise exception 'auction_own_listing' using errcode = '23514';
  end if;
  select * into v_product from public.products where id = a.product_id;
  if v_product.status <> 'published' then
    raise exception 'auction_listing_unavailable' using errcode = '23514';
  end if;
  if not public.auction_viewer_allowed(a.product_id) then
    raise exception 'auction_audience_restricted' using errcode = '42501';
  end if;
  if not exists (select 1 from public.profiles
                  where id = v_uid and account_status = 'active') then
    raise exception 'auction_account_not_active' using errcode = '42501';
  end if;

  insert into public.auction_bids (auction_id, bidder_id, amount, max_amount)
  values (a.id, v_uid, a.buy_now_price, a.buy_now_price);
  update public.product_auctions
     set status = 'ended_won', winner_id = v_uid,
         winning_price = buy_now_price, current_price = buy_now_price,
         current_bidder_id = v_uid, current_max_bid = buy_now_price,
         bid_count = bid_count + 1, finalized_at = now(), updated_at = now()
   where id = a.id returning * into a;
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
  if a.status <> 'active' then
    raise exception 'auction_ended' using errcode = '23514';
  end if;
  if a.bid_count > 0 then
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

create or replace function public.set_auction_watch(
  p_auction_id uuid, p_watch boolean
) returns boolean
language plpgsql security definer
set search_path = ''
as $$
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
$$;
revoke all on function public.set_auction_watch(uuid, boolean)
  from public, anon;
grant execute on function public.set_auction_watch(uuid, boolean)
  to authenticated;

-- While an auction is active the listing terms are frozen: price,
-- quantity and audience cannot move under bidders, and the seller
-- cannot archive it away. Draft -> published (image review) and
-- account freeze stay allowed.
create or replace function public.guard_auction_listing_product_update()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
begin
  if exists (select 1 from public.product_auctions
              where product_id = old.id and status = 'active')
     and new.frozen_by_account is not distinct from old.frozen_by_account
     and (new.price is distinct from old.price
          or new.quantity is distinct from old.quantity
          or new.audience is distinct from old.audience
          or (new.status is distinct from old.status
              and not (old.status = 'draft' and new.status = 'published'))) then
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

-- Offers on an auction listing would bypass bidding entirely.
create or replace function public.guard_auction_listing_offer_insert()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
begin
  if exists (select 1 from public.product_auctions
              where product_id = new.product_id and status = 'active') then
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

-- Order insert/accept guards, extended for auction winner orders.
-- Bodies are the current TEST/PROD versions with only the
-- source_auction_id branches and the active-auction block added.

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

  -- An active auction listing can only be bought by bidding (or
  -- buy-now before the first bid); normal orders at the starting
  -- price would sell the item out from under the bidders.
  IF NEW.source_auction_id IS NULL AND EXISTS (
    SELECT 1 FROM public.product_auctions a
    WHERE a.product_id = NEW.product_id AND a.status = 'active'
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
