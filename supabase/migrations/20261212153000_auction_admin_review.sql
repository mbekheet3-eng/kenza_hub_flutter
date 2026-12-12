-- Auction pre-publish admin approval: seller submissions wait in
-- pending_review; only admin-approved auctions become active/public.
alter table public.product_auctions
  add column if not exists duration_days integer not null default 3,
  add column if not exists reviewed_by uuid references auth.users(id) on delete set null,
  add column if not exists reviewed_at timestamptz,
  add column if not exists review_note text;
alter table public.product_auctions drop constraint if exists product_auctions_status_check;
alter table public.product_auctions add constraint product_auctions_status_check
  check (status in ('pending_review','active','ended_won','ended_no_sale','cancelled','rejected'));
drop index if exists public.product_auctions_one_active_per_product;
create unique index product_auctions_one_active_per_product
  on public.product_auctions (product_id)
  where status in ('pending_review','active');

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

  -- Pre-publish admin review (rare/original pieces only): the
  -- auction is not public and cannot receive bids until an admin
  -- approves it; approval restarts starts_at/ends_at so review
  -- time never eats the seller's chosen duration.
  insert into public.product_auctions (
    product_id, seller_id, starting_price, reserve_price, buy_now_price,
    bid_increment, status, duration_days, starts_at, ends_at
  ) values (
    p_product_id, v_uid, p_starting_price, p_reserve_price, p_buy_now_price,
    p_bid_increment, 'pending_review', p_duration_days,
    now(), now() + make_interval(days => p_duration_days)
  ) returning * into a;
  return public.auction_public_json(a);
end;
$$;
revoke all on function public.create_product_auction(
  uuid, numeric, numeric, numeric, integer, numeric) from public, anon;
grant execute on function public.create_product_auction(
  uuid, numeric, numeric, numeric, integer, numeric) to authenticated;


-- Pending/rejected auctions are visible only to seller/admin.
create or replace function public.get_product_auction(p_product_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare a public.product_auctions%rowtype;
begin
  if not public.auction_viewer_allowed(p_product_id) then return null; end if;
  select * into a from public.product_auctions where product_id = p_product_id
   order by (status in ('pending_review','active')) desc, created_at desc limit 1 for update;
  if not found then return null; end if;
  if a.status in ('pending_review','rejected')
     and (select auth.uid()) is distinct from a.seller_id
     and not public.is_kenza_admin() then return null; end if;
  a := public.finalize_auction_row(a);
  return public.auction_public_json(a);
end; $$;
revoke all on function public.get_product_auction(uuid) from public;
grant execute on function public.get_product_auction(uuid) to anon, authenticated;

create or replace function public.admin_list_pending_auctions(p_limit integer default 100)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_kenza_admin() then raise exception 'admin_only' using errcode='42501'; end if;
  return coalesce((select jsonb_agg(row_to_json(t)) from (
    select a.id, a.product_id, a.seller_id, a.starting_price, a.reserve_price,
           a.buy_now_price, a.duration_days, a.created_at,
           p.title as product_title, p.description as product_description,
           p.condition as product_condition, pr.display_name as seller_name
      from public.product_auctions a
      join public.products p on p.id=a.product_id
      left join public.profiles pr on pr.id=a.seller_id
     where a.status='pending_review' order by a.created_at asc
     limit greatest(1, least(coalesce(p_limit,100),200))) t), '[]'::jsonb);
end; $$;
revoke all on function public.admin_list_pending_auctions(integer) from public, anon;
grant execute on function public.admin_list_pending_auctions(integer) to authenticated;

create or replace function public.admin_review_auction(
  p_auction_id uuid, p_approve boolean, p_note text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare a public.product_auctions%rowtype;
begin
  if not public.is_kenza_admin() then raise exception 'admin_only' using errcode='42501'; end if;
  select * into a from public.product_auctions where id=p_auction_id for update;
  if not found or a.status <> 'pending_review' then
    raise exception 'auction_not_pending_review' using errcode='23514'; end if;
  if p_approve then
    update public.product_auctions set status='active', starts_at=now(),
      ends_at=now()+make_interval(days=>duration_days),
      reviewed_by=(select auth.uid()), reviewed_at=now(),
      review_note=nullif(trim(coalesce(p_note,'')),''), updated_at=now()
     where id=a.id returning * into a;
    perform public.auction_notify(a.seller_id,'auction_ended','تمت الموافقة على المزاد',
      'مزادك اتوافق عليه وبقى ظاهر للمشترين.',a,'review_approved');
  else
    if nullif(trim(coalesce(p_note,'')),'') is null then
      raise exception 'auction_review_reason_required' using errcode='22023'; end if;
    update public.product_auctions set status='rejected', finalized_at=now(),
      reviewed_by=(select auth.uid()), reviewed_at=now(),
      review_note=trim(p_note), updated_at=now()
     where id=a.id returning * into a;
    perform public.auction_notify(a.seller_id,'auction_ended','لم تتم الموافقة على المزاد',
      'سبب الرفض: '||trim(p_note),a,'review_rejected');
  end if;
  return public.auction_public_json(a);
end; $$;
revoke all on function public.admin_review_auction(uuid,boolean,text) from public, anon;
grant execute on function public.admin_review_auction(uuid,boolean,text) to authenticated;
