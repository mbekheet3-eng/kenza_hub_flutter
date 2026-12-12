-- Auction priorities 2-4 backend (approved 2026-12-12, «كمل»).
-- TEST first; PROD only after the owner's explicit approval.
-- Scope: notifications, my-auctions data, seller stats, admin audit.
-- No UI here; the client consumes these RPCs/types.
--
-- Eligibility: auctions are «مزادات على منتجات ومقتنيات تستحق
-- الاقتناء» -- any valuable product/collectible in any category may
-- be submitted; there is deliberately NO server-side category or
-- rarity restriction. The final decision is the Kanza admin review
-- (auction_settings.admin_review_required, default ON).
--
-- Already shipped by priority 1 and NOT duplicated here: outbid,
-- won, lost, sold, no-sale, ended, unpaid notifications; secret
-- reserve/maxima with reserve_met boolean; min_next_bid /
-- current_price / bid_count / ends_at in auction_public_json.
-- This migration adds: ending-soon (24h + 1h) and payment-deadline
-- (6h + 1h) reminders, distinct approved/rejected notification
-- types, get_my_auctions, seller/admin auction stats, and an
-- append-only auction audit log. Reserve amounts and proxy maxima
-- are never returned and never written to the audit log.

-- ------------------------------------------------------------------
-- 1. Notification types: append only what is missing.
-- ------------------------------------------------------------------
do $$
declare
  v_def text;
  v_inner text;
  v_add text := '';
  v_type text;
begin
  select pg_get_constraintdef(oid) into v_def
    from pg_constraint
   where conrelid = 'public.notifications'::regclass
     and conname = 'notifications_type_check';
  if v_def is null then
    return;
  end if;
  foreach v_type in array array[
    'auction_ending_soon', 'auction_payment_deadline',
    'auction_approved', 'auction_rejected']
  loop
    if v_def not like '%' || v_type || '%' then
      v_add := v_add || ', ''' || v_type || '''::text';
    end if;
  end loop;
  if v_add <> '' then
    v_inner := substring(v_def from 'ARRAY\[(.*)\]');
    if v_inner is null then
      raise exception 'notifications_type_check shape not recognised: %', v_def;
    end if;
    execute 'alter table public.notifications '
      || 'drop constraint notifications_type_check';
    execute 'alter table public.notifications '
      || 'add constraint notifications_type_check check (type = any (array['
      || v_inner || v_add || ']))';
  end if;
end $$;

-- ------------------------------------------------------------------
-- 2. Append-only audit log: submissions, admin decisions and every
--    status change, plus review-setting flips. Written only by
--    triggers (security definer); client roles get no access, the
--    admin reads through admin_list_auction_audit(). Metadata holds
--    public facts only (prices that are already public, bid count,
--    has_reserve boolean) -- never reserve_price or any maximum.
-- ------------------------------------------------------------------
create table if not exists public.auction_audit_log (
  id bigint generated always as identity primary key,
  auction_id uuid references public.product_auctions(id) on delete set null,
  product_id uuid,
  actor_id uuid references auth.users(id) on delete set null,
  action text not null check (action in (
    'submitted', 'approved', 'rejected', 'status_changed',
    'review_setting_changed')),
  old_status text,
  new_status text,
  note text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists auction_audit_log_auction_idx
  on public.auction_audit_log (auction_id, created_at desc);
create index if not exists auction_audit_log_created_idx
  on public.auction_audit_log (created_at desc);
alter table public.auction_audit_log enable row level security;
revoke all on public.auction_audit_log from public, anon, authenticated;

create or replace function public.auction_audit_trigger()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
declare
  v_action text;
begin
  if tg_op = 'INSERT' then
    insert into public.auction_audit_log
      (auction_id, product_id, actor_id, action, new_status, metadata)
    values (new.id, new.product_id, (select auth.uid()), 'submitted',
            new.status,
            jsonb_build_object(
              'starting_price', new.starting_price,
              'has_reserve', new.reserve_price is not null,
              'buy_now_price', new.buy_now_price,
              'duration_days', new.duration_days));
    return new;
  end if;
  if new.status is distinct from old.status then
    v_action := case
      when old.status = 'pending_review' and new.status = 'active'
        then 'approved'
      when old.status = 'pending_review' and new.status = 'rejected'
        then 'rejected'
      else 'status_changed' end;
    insert into public.auction_audit_log
      (auction_id, product_id, actor_id, action, old_status, new_status,
       note, metadata)
    values (new.id, new.product_id,
            coalesce((select auth.uid()), new.reviewed_by),
            v_action, old.status, new.status,
            case when v_action in ('approved', 'rejected')
                 then new.review_note end,
            jsonb_build_object(
              'bid_count', new.bid_count,
              'current_price', new.current_price,
              'winning_price', new.winning_price,
              'has_reserve', new.reserve_price is not null,
              'order_id', new.order_id));
  end if;
  return new;
end;
$$;
revoke all on function public.auction_audit_trigger()
  from public, anon, authenticated;
drop trigger if exists trg_auction_audit on public.product_auctions;
create trigger trg_auction_audit
  after insert or update of status on public.product_auctions
  for each row execute function public.auction_audit_trigger();

create or replace function public.auction_settings_audit_trigger()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
begin
  if new.admin_review_required is distinct from old.admin_review_required then
    insert into public.auction_audit_log
      (actor_id, action, metadata)
    values ((select auth.uid()), 'review_setting_changed',
            jsonb_build_object(
              'admin_review_required', new.admin_review_required));
  end if;
  return new;
end;
$$;
revoke all on function public.auction_settings_audit_trigger()
  from public, anon, authenticated;
drop trigger if exists trg_auction_settings_audit
  on public.auction_settings;
create trigger trg_auction_settings_audit
  after update on public.auction_settings
  for each row execute function public.auction_settings_audit_trigger();

create or replace function public.admin_list_auction_audit(
  p_auction_id uuid default null,
  p_limit integer default 100
) returns jsonb
language plpgsql security definer
set search_path = ''
as $$
begin
  if not public.is_kenza_admin() then
    raise exception 'admin_only' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(row_to_json(t)) from (
    select l.id, l.auction_id, l.product_id, l.actor_id,
           pr.display_name as actor_name, l.action, l.old_status,
           l.new_status, l.note, l.metadata, l.created_at,
           p.title as product_title
      from public.auction_audit_log l
      left join public.profiles pr on pr.id = l.actor_id
      left join public.products p on p.id = l.product_id
     where p_auction_id is null or l.auction_id = p_auction_id
     order by l.created_at desc, l.id desc
     limit greatest(1, least(coalesce(p_limit, 100), 200))) t),
    '[]'::jsonb);
end;
$$;
revoke all on function public.admin_list_auction_audit(uuid, integer)
  from public, anon;
grant execute on function public.admin_list_auction_audit(uuid, integer)
  to authenticated;

-- ------------------------------------------------------------------
-- 3. Public projection enrichment: server clock, countdown helpers,
--    watcher / unique-bidder counts, ending-soon flag, and (winner
--    or seller only) the payment deadline + order payment state.
--    review_note goes to the seller only (rejection reason).
-- ------------------------------------------------------------------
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
    'unique_bidders_count', (
      select count(distinct b.bidder_id) from public.auction_bids b
       where b.auction_id = a.id),
    'watchers_count', (
      select count(*) from public.auction_watches w
       where w.auction_id = a.id),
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
    'ending_soon',
      a.status = 'active' and a.ends_at > now()
      and a.ends_at <= now() + interval '1 hour',
    'starts_at', a.starts_at,
    'ends_at', a.ends_at,
    'server_now', now(),
    'seconds_remaining',
      greatest(0, floor(extract(epoch from (a.ends_at - now())))::bigint),
    'extension_count', a.extension_count,
    'winner_id', a.winner_id,
    'winning_price', a.winning_price,
    'order_id', a.order_id,
    'payment_due_at', case
      when (select auth.uid()) in (a.seller_id, a.winner_id)
      then (select coalesce(o.payment_due_at, o.hold_expires_at)
              from public.product_orders o where o.id = a.order_id)
      end,
    'order_payment_status', case
      when (select auth.uid()) in (a.seller_id, a.winner_id)
      then (select o.payment_status
              from public.product_orders o where o.id = a.order_id)
      end,
    'review_note', case
      when (select auth.uid()) = a.seller_id then a.review_note end,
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

-- ------------------------------------------------------------------
-- 4. Admin review: same revalidation as priority 1, but the seller
--    notification now carries its own type (auction_approved /
--    auction_rejected instead of auction_ended) and names the
--    product. The audit trigger records the decision + note.
-- ------------------------------------------------------------------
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
  select * into v_product from public.products where id = a.product_id;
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
    perform public.auction_notify(a.seller_id, 'auction_approved',
      'تمت الموافقة على المزاد',
      'مزاد «' || coalesce(v_product.title, '')
        || '» اتوافق عليه وبقى ظاهر للمشترين.', a, 'review_approved');
  else
    if nullif(trim(coalesce(p_note, '')), '') is null then
      raise exception 'auction_review_reason_required'
        using errcode = '22023';
    end if;
    update public.product_auctions set status = 'rejected',
      finalized_at = now(), reviewed_by = (select auth.uid()),
      reviewed_at = now(), review_note = trim(p_note), updated_at = now()
     where id = a.id returning * into a;
    perform public.auction_notify(a.seller_id, 'auction_rejected',
      'لم تتم الموافقة على المزاد',
      'مزاد «' || coalesce(v_product.title, '') || '» ما اتوافقش عليه. سبب الرفض: '
        || trim(p_note), a, 'review_rejected');
  end if;
  return public.auction_public_json(a);
end; $$;
revoke all on function public.admin_review_auction(uuid, boolean, text)
  from public, anon;
grant execute on function public.admin_review_auction(uuid, boolean, text)
  to authenticated;

-- ------------------------------------------------------------------
-- 5. Reminders (cron / service role only, idempotent via the
--    notification event_key): ending soon at 24h and 1h for
--    watchers + bidders + seller; payment deadline at 6h and 1h
--    for the unpaid winner. Returns notifications inserted.
-- ------------------------------------------------------------------
create or replace function public.process_auction_reminders()
returns integer
language plpgsql security definer
set search_path = ''
as $$
declare
  v_count integer := 0;
  v_before integer;
  r record;
  a public.product_auctions%rowtype;
begin
  -- Ending soon: one pass per threshold; event_key makes re-runs
  -- and overlapping cron ticks no-ops.
  for r in
    select threshold.suffix, threshold.win, threshold.label
      from (values ('ending_soon_24h', interval '24 hours', 'أقل من يوم'),
                   ('ending_soon_1h', interval '1 hour', 'أقل من ساعة'))
           as threshold(suffix, win, label)
  loop
    for a in
      select * from public.product_auctions
       where status = 'active'
         and ends_at > now()
         and ends_at <= now() + r.win
    loop
      select count(*) into v_before from public.notifications
       where event_key like 'auction:' || a.id::text || ':' || r.suffix || ':%';
      perform public.auction_notify(
        recipient.user_id, 'auction_ending_soon', 'المزاد قرب يخلص',
        'مزاد «' || coalesce(
            (select title from public.products where id = a.product_id), '')
          || '» هيخلص خلال ' || r.label
          || case when a.current_price is not null
                  then '، والسعر الحالي ' || a.current_price::text || ' ج.م.'
                  else '.' end,
        a, r.suffix)
      from (
        select w.user_id from public.auction_watches w
         where w.auction_id = a.id
        union
        select b.bidder_id from public.auction_bids b
         where b.auction_id = a.id
        union
        select a.seller_id
      ) recipient;
      select v_count + count(*) - v_before into v_count
        from public.notifications
       where event_key like 'auction:' || a.id::text || ':' || r.suffix || ':%';
    end loop;
  end loop;

  -- Payment deadline approaching for unpaid auction winners.
  for r in
    select threshold.suffix, threshold.win, threshold.label
      from (values ('payment_deadline_6h', interval '6 hours', '٦ ساعات'),
                   ('payment_deadline_1h', interval '1 hour', 'ساعة واحدة'))
           as threshold(suffix, win, label)
  loop
    for a in
      select pa.* from public.product_auctions pa
        join public.product_orders o on o.id = pa.order_id
       where pa.status = 'ended_won'
         and pa.winner_id is not null
         and o.status = 'accepted'
         and o.payment_status = 'unpaid'
         and coalesce(o.payment_due_at, o.hold_expires_at) > now()
         and coalesce(o.payment_due_at, o.hold_expires_at)
             <= now() + r.win
    loop
      select count(*) into v_before from public.notifications
       where event_key = 'auction:' || a.id::text || ':' || r.suffix
                         || ':' || a.winner_id::text;
      perform public.auction_notify(
        a.winner_id, 'auction_payment_deadline', 'مهلة دفع المزاد قربت تخلص',
        'فاضل أقل من ' || r.label || ' على مهلة دفع مزاد «' || coalesce(
            (select title from public.products where id = a.product_id), '')
          || '» بسعر ' || a.winning_price::text
          || ' ج.م. ادفع من طلباتك قبل ما المهلة تخلص ويتلغي الطلب.',
        a, r.suffix);
      select v_count + count(*) - v_before into v_count
        from public.notifications
       where event_key = 'auction:' || a.id::text || ':' || r.suffix
                         || ':' || a.winner_id::text;
    end loop;
  end loop;

  return v_count;
end;
$$;
revoke all on function public.process_auction_reminders()
  from public, anon, authenticated;
grant execute on function public.process_auction_reminders()
  to service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    if exists (select 1 from cron.job
                where jobname = 'kenza-auction-reminders') then
      perform cron.unschedule('kenza-auction-reminders');
    end if;
    perform cron.schedule('kenza-auction-reminders', '*/5 * * * *',
                          'select public.process_auction_reminders()');
  end if;
end $$;

-- ------------------------------------------------------------------
-- 6. My auctions: one RPC for the account screen sections.
--    p_section: watching | bidding | won | selling | ended |
--    history | all. Rows carry the public projection (reserve_met
--    boolean, min_next_bid, counts, countdown) + product card
--    fields + the caller's relation. Pending/rejected rows appear
--    only for their seller (selling/history), never for others.
-- ------------------------------------------------------------------
create index if not exists auction_watches_user_idx
  on public.auction_watches (user_id, created_at desc);
create index if not exists product_auctions_winner_idx
  on public.product_auctions (winner_id, finalized_at desc)
  where winner_id is not null;

create or replace function public.get_my_auctions(
  p_section text default 'all',
  p_limit integer default 50
) returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
begin
  if v_uid is null then
    raise exception 'auction_login_required' using errcode = '42501';
  end if;
  if p_section not in ('watching','bidding','won','selling','ended',
                       'history','all') then
    raise exception 'auction_invalid_section' using errcode = '22023';
  end if;
  return coalesce((select jsonb_agg(row_data order by sort_group asc, sort_at asc nulls last, ended_at desc)
    from (
      select
        case when a.status in ('pending_review','active') then 0 else 1 end
          as sort_group,
        case when a.status in ('pending_review','active') then a.ends_at
             end as sort_at,
        public.auction_public_json(a) || jsonb_build_object(
          'product_title', p.title,
          'product_condition', p.condition,
          'product_audience', p.audience,
          'product_category_id', p.category_id,
          'product_image_path', (
            select pi.storage_path from public.product_images pi
             where pi.product_id = p.id
             order by pi.sort_order asc, pi.created_at asc limit 1),
          'is_bidding', exists (
            select 1 from public.auction_bids b
             where b.auction_id = a.id and b.bidder_id = v_uid),
          'my_last_bid_at', (
            select max(b.created_at) from public.auction_bids b
             where b.auction_id = a.id and b.bidder_id = v_uid),
          'watched_at', (
            select w.created_at from public.auction_watches w
             where w.auction_id = a.id and w.user_id = v_uid),
          'finalized_at', a.finalized_at,
          'created_at', a.created_at
        ) as row_data,
        coalesce(a.finalized_at, a.created_at) as ended_at
      from public.product_auctions a
      join public.products p on p.id = a.product_id
     where (
         (p_section in ('watching','all') and exists (
            select 1 from public.auction_watches w
             where w.auction_id = a.id and w.user_id = v_uid)
          and a.status = 'active')
         or (p_section in ('bidding','all') and exists (
            select 1 from public.auction_bids b
             where b.auction_id = a.id and b.bidder_id = v_uid)
          and a.status = 'active')
         or (p_section in ('won','all') and a.winner_id = v_uid
             and a.status = 'ended_won')
         or (p_section in ('selling','all') and a.seller_id = v_uid
             and a.status in ('pending_review','active','ended_won'))
         or (p_section in ('ended','history','all')
             and a.status in ('ended_won','ended_no_sale','ended_unpaid',
                              'cancelled','rejected')
             and (a.seller_id = v_uid or a.winner_id = v_uid
                  or exists (select 1 from public.auction_bids b
                              where b.auction_id = a.id
                                and b.bidder_id = v_uid)
                  or exists (select 1 from public.auction_watches w
                              where w.auction_id = a.id
                                and w.user_id = v_uid)))
       )
       -- A pending/rejected auction is its seller's business only.
       and (a.status not in ('pending_review','rejected')
            or a.seller_id = v_uid)
     order by sort_group asc,
              case when a.status in ('pending_review','active')
                   then a.ends_at end asc nulls last,
              coalesce(a.finalized_at, a.created_at) desc
     limit least(greatest(coalesce(p_limit, 50), 1), 100)
    ) rows), '[]'::jsonb);
end;
$$;
revoke all on function public.get_my_auctions(text, integer)
  from public, anon;
grant execute on function public.get_my_auctions(text, integer)
  to authenticated;

-- ------------------------------------------------------------------
-- 7. Seller auction stats (own auctions only) + admin overview.
--    Money sums use winning_price (public after finalize) and the
--    order payment state; no reserve/maximum anywhere.
-- ------------------------------------------------------------------
create or replace function public.get_seller_auction_stats()
returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v_uid uuid := (select auth.uid());
  v_result jsonb;
begin
  if v_uid is null then
    raise exception 'auction_login_required' using errcode = '42501';
  end if;
  select jsonb_build_object(
    'total_auctions', count(*),
    'pending_review', count(*) filter (where a.status = 'pending_review'),
    'active', count(*) filter (where a.status = 'active'),
    'ending_soon_24h', count(*) filter (
      where a.status = 'active' and a.ends_at > now()
        and a.ends_at <= now() + interval '24 hours'),
    'ended_won', count(*) filter (where a.status = 'ended_won'),
    'ended_no_sale', count(*) filter (where a.status = 'ended_no_sale'),
    'ended_unpaid', count(*) filter (where a.status = 'ended_unpaid'),
    'rejected', count(*) filter (where a.status = 'rejected'),
    'cancelled', count(*) filter (where a.status = 'cancelled'),
    'total_bids', coalesce(sum(a.bid_count), 0),
    'active_bids', coalesce(sum(a.bid_count)
                             filter (where a.status = 'active'), 0),
    'watchers', (select count(*) from public.auction_watches w
                  join public.product_auctions pa on pa.id = w.auction_id
                 where pa.seller_id = v_uid),
    'gross_winning_value', coalesce(sum(a.winning_price)
                             filter (where a.status = 'ended_won'), 0),
    'paid_value', coalesce(sum(a.winning_price) filter (
      where a.status = 'ended_won' and exists (
        select 1 from public.product_orders o
         where o.id = a.order_id and o.payment_status = 'paid')), 0),
    'awaiting_payment', count(*) filter (
      where a.status = 'ended_won' and exists (
        select 1 from public.product_orders o
         where o.id = a.order_id and o.payment_status = 'unpaid'
           and o.status = 'accepted')),
    'sell_through_rate', case
      when count(*) filter (where a.status in
             ('ended_won','ended_no_sale','ended_unpaid')) = 0 then null
      else round(count(*) filter (where a.status = 'ended_won')::numeric
                 / count(*) filter (where a.status in
                     ('ended_won','ended_no_sale','ended_unpaid')), 4)
      end
  ) into v_result
  from public.product_auctions a
  where a.seller_id = v_uid;
  return v_result;
end;
$$;
revoke all on function public.get_seller_auction_stats() from public, anon;
grant execute on function public.get_seller_auction_stats()
  to authenticated;

create or replace function public.admin_auction_stats()
returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v_result jsonb;
begin
  if not public.is_kenza_admin() then
    raise exception 'admin_only' using errcode = '42501';
  end if;
  select jsonb_build_object(
    'admin_review_required', coalesce(
      (select admin_review_required from public.auction_settings where id),
      true),
    'pending_review', count(*) filter (where a.status = 'pending_review'),
    'active', count(*) filter (where a.status = 'active'),
    'ending_soon_24h', count(*) filter (
      where a.status = 'active' and a.ends_at > now()
        and a.ends_at <= now() + interval '24 hours'),
    'ended_won', count(*) filter (where a.status = 'ended_won'),
    'ended_no_sale', count(*) filter (where a.status = 'ended_no_sale'),
    'ended_unpaid', count(*) filter (where a.status = 'ended_unpaid'),
    'rejected', count(*) filter (where a.status = 'rejected'),
    'awaiting_payment', count(*) filter (
      where a.status = 'ended_won' and exists (
        select 1 from public.product_orders o
         where o.id = a.order_id and o.payment_status = 'unpaid'
           and o.status = 'accepted')),
    'finalize_failures', count(*) filter (
      where a.finalize_error is not null),
    'total_bids', coalesce(sum(a.bid_count), 0),
    'gross_winning_value', coalesce(sum(a.winning_price)
                             filter (where a.status = 'ended_won'), 0)
  ) into v_result
  from public.product_auctions a;
  return v_result;
end;
$$;
revoke all on function public.admin_auction_stats() from public, anon;
grant execute on function public.admin_auction_stats() to authenticated;
