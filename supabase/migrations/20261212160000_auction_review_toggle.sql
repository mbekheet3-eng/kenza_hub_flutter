-- Server-side switch for auction pre-publish admin review.
-- Default ON (rare/original pieces only, admin approves before
-- publish). The owner can turn it OFF for a trial and back ON
-- with one UPDATE, no app build:
--   update public.auction_settings
--      set admin_review_required = false, updated_at = now() where id;
--   -- re-enable the gate:
--   update public.auction_settings
--      set admin_review_required = true, updated_at = now() where id;
create table if not exists public.auction_settings (
  id boolean primary key default true check (id),
  admin_review_required boolean not null default true,
  updated_at timestamptz not null default now()
);
insert into public.auction_settings (id) values (true)
on conflict (id) do nothing;
alter table public.auction_settings enable row level security;
-- No policies: only security-definer functions / service role read it.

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
              where product_id = p_product_id and status in ('pending_review','active')) then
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

  -- Pre-publish admin review (rare/original pieces only) is a
  -- server-side switch (public.auction_settings.admin_review_required):
  -- when on, the auction waits in pending_review until an admin
  -- approves it; when off (owner trial), it goes active at once.
  -- Flipping the switch needs no app build.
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


