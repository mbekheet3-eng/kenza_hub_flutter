-- EXACT LIVE SUPABASE MIGRATION HISTORY ROWS NOT FOUND BY NAME IN THE GITHUB MIGRATIONS DIRECTORY
-- Project: mxdcfewkajwvtwtjoeia
-- Captured: 2026-11-28
-- Archive/reference only: do not apply this combined file as one migration.
-- To restore repository history, split each section into its own timestamped migration file after review.

-- ============================================================================
-- version: 20261109220347
-- name: marketplace_orders_offers_messaging
-- ============================================================================

create table public.product_orders (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete restrict,
  buyer_id uuid not null references auth.users(id) on delete restrict,
  seller_id uuid not null references auth.users(id) on delete restrict,
  agreed_price numeric(12,2) not null check (agreed_price > 0),
  currency text not null default 'EGP' check (currency ~ '^[A-Z]{3}$'),
  status text not null default 'pending' check (status in ('pending','accepted','rejected','cancelled','completed')),
  buyer_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint product_orders_distinct_parties check (buyer_id <> seller_id)
);

create index product_orders_buyer_created_idx on public.product_orders (buyer_id, created_at desc);
create index product_orders_seller_created_idx on public.product_orders (seller_id, created_at desc);

create table public.product_offers (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete restrict,
  buyer_id uuid not null references auth.users(id) on delete restrict,
  seller_id uuid not null references auth.users(id) on delete restrict,
  offered_price numeric(12,2) not null check (offered_price > 0),
  currency text not null default 'EGP' check (currency ~ '^[A-Z]{3}$'),
  status text not null default 'pending' check (status in ('pending','accepted','rejected','withdrawn','expired')),
  message text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint product_offers_distinct_parties check (buyer_id <> seller_id)
);

create index product_offers_buyer_created_idx on public.product_offers (buyer_id, created_at desc);
create index product_offers_seller_created_idx on public.product_offers (seller_id, created_at desc);

create table public.conversations (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete restrict,
  buyer_id uuid not null references auth.users(id) on delete restrict,
  seller_id uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  last_message_at timestamptz not null default now(),
  constraint conversations_distinct_parties check (buyer_id <> seller_id),
  constraint conversations_unique_product_pair unique (product_id, buyer_id, seller_id)
);

create index conversations_buyer_last_message_idx on public.conversations (buyer_id, last_message_at desc);
create index conversations_seller_last_message_idx on public.conversations (seller_id, last_message_at desc);

create table public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete restrict,
  sender_id uuid not null references auth.users(id) on delete restrict,
  body text not null check (length(trim(body)) between 1 and 4000),
  created_at timestamptz not null default now(),
  read_at timestamptz
);

create index messages_conversation_created_idx on public.messages (conversation_id, created_at asc);

alter table public.product_orders enable row level security;
alter table public.product_offers enable row level security;
alter table public.conversations enable row level security;
alter table public.messages enable row level security;

create policy "Order participants can read their orders"
on public.product_orders for select to authenticated
using ((select auth.uid()) = buyer_id or (select auth.uid()) = seller_id);

create policy "Buyers can create orders for published products"
on public.product_orders for insert to authenticated
with check (
  (select auth.uid()) = buyer_id
  and buyer_id <> seller_id
  and exists (
    select 1 from public.products p
    where p.id = product_id and p.owner_id = seller_id and p.status = 'published'
  )
);

create policy "Order participants can update status"
on public.product_orders for update to authenticated
using ((select auth.uid()) = buyer_id or (select auth.uid()) = seller_id)
with check ((select auth.uid()) = buyer_id or (select auth.uid()) = seller_id);

create policy "Offer participants can read their offers"
on public.product_offers for select to authenticated
using ((select auth.uid()) = buyer_id or (select auth.uid()) = seller_id);

create policy "Buyers can create offers for published products"
on public.product_offers for insert to authenticated
with check (
  (select auth.uid()) = buyer_id
  and buyer_id <> seller_id
  and exists (
    select 1 from public.products p
    where p.id = product_id and p.owner_id = seller_id and p.status = 'published'
  )
);

create policy "Offer participants can update offers"
on public.product_offers for update to authenticated
using ((select auth.uid()) = buyer_id or (select auth.uid()) = seller_id)
with check ((select auth.uid()) = buyer_id or (select auth.uid()) = seller_id);

create policy "Conversation participants can read conversations"
on public.conversations for select to authenticated
using ((select auth.uid()) = buyer_id or (select auth.uid()) = seller_id);

create policy "Buyer can start conversation with product seller"
on public.conversations for insert to authenticated
with check (
  (select auth.uid()) = buyer_id
  and buyer_id <> seller_id
  and exists (
    select 1 from public.products p
    where p.id = product_id and p.owner_id = seller_id and p.status = 'published'
  )
);

create policy "Conversation participants can read messages"
on public.messages for select to authenticated
using (
  exists (
    select 1 from public.conversations c
    where c.id = conversation_id
      and ((select auth.uid()) = c.buyer_id or (select auth.uid()) = c.seller_id)
  )
);

create policy "Participants can send messages as themselves"
on public.messages for insert to authenticated
with check (
  (select auth.uid()) = sender_id
  and exists (
    select 1 from public.conversations c
    where c.id = conversation_id
      and ((select auth.uid()) = c.buyer_id or (select auth.uid()) = c.seller_id)
  )
);

grant select, insert on public.product_orders to authenticated;
grant update (status, updated_at) on public.product_orders to authenticated;
grant select, insert on public.product_offers to authenticated;
grant update (status, updated_at) on public.product_offers to authenticated;
grant select, insert on public.conversations to authenticated;
grant select, insert on public.messages to authenticated;

revoke all on public.product_orders, public.product_offers, public.conversations, public.messages from anon;


-- ============================================================================
-- version: 20261109220351
-- name: tighten_order_offer_status_permissions
-- ============================================================================

drop policy "Order participants can update status" on public.product_orders;
create policy "Buyer can cancel pending or complete accepted order"
on public.product_orders for update to authenticated
using (
  (select auth.uid()) = buyer_id
  and status in ('pending','accepted')
)
with check (
  (select auth.uid()) = buyer_id
  and (
    (status = 'cancelled')
    or (status = 'completed')
  )
);

create policy "Seller can accept or reject pending order"
on public.product_orders for update to authenticated
using ((select auth.uid()) = seller_id and status = 'pending')
with check (
  (select auth.uid()) = seller_id
  and status in ('accepted','rejected')
);

drop policy "Offer participants can update offers" on public.product_offers;
create policy "Buyer can withdraw pending offer"
on public.product_offers for update to authenticated
using ((select auth.uid()) = buyer_id and status = 'pending')
with check ((select auth.uid()) = buyer_id and status = 'withdrawn');

create policy "Seller can respond to pending offer"
on public.product_offers for update to authenticated
using ((select auth.uid()) = seller_id and status = 'pending')
with check ((select auth.uid()) = seller_id and status in ('accepted','rejected'));


-- ============================================================================
-- version: 20261109220353
-- name: enforce_valid_order_transitions
-- ============================================================================

drop policy "Buyer can cancel pending or complete accepted order" on public.product_orders;
create policy "Buyer can cancel pending order"
on public.product_orders for update to authenticated
using ((select auth.uid()) = buyer_id and status = 'pending')
with check ((select auth.uid()) = buyer_id and status = 'cancelled');

create policy "Buyer can complete accepted order"
on public.product_orders for update to authenticated
using ((select auth.uid()) = buyer_id and status = 'accepted')
with check ((select auth.uid()) = buyer_id and status = 'completed');


-- ============================================================================
-- version: 20261109220359
-- name: index_marketplace_transaction_foreign_keys
-- ============================================================================

create index product_orders_product_id_idx on public.product_orders(product_id);
create index product_offers_product_id_idx on public.product_offers(product_id);
create index messages_sender_id_idx on public.messages(sender_id);


-- ============================================================================
-- version: 20261109225415
-- name: create_user_favorites
-- ============================================================================
create table if not exists public.favorites (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete cascade,
  created_at timestamptz not null default now(),
  constraint favorites_user_product_unique unique (user_id, product_id)
);

create index if not exists favorites_user_created_at_idx
  on public.favorites (user_id, created_at desc);

create index if not exists favorites_product_id_idx
  on public.favorites (product_id);

alter table public.favorites enable row level security;

drop policy if exists "Users can view their own favorites" on public.favorites;
create policy "Users can view their own favorites"
  on public.favorites for select
  to authenticated
  using ((select auth.uid()) = user_id);

drop policy if exists "Users can add their own favorites" on public.favorites;
create policy "Users can add their own favorites"
  on public.favorites for insert
  to authenticated
  with check (
    (select auth.uid()) = user_id
    and exists (
      select 1
      from public.products p
      where p.id = product_id
        and p.status = 'published'
    )
  );

drop policy if exists "Users can remove their own favorites" on public.favorites;
create policy "Users can remove their own favorites"
  on public.favorites for delete
  to authenticated
  using ((select auth.uid()) = user_id);

grant select, insert, delete on public.favorites to authenticated;
revoke all on public.favorites from anon;

-- ============================================================================
-- version: 20261109232206
-- name: central_notifications_and_device_tokens
-- ============================================================================

create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  type text not null check (type in ('new_message','new_offer','offer_accepted','offer_rejected','new_order','order_accepted','order_rejected','order_updated')),
  title text not null,
  body text not null,
  data jsonb not null default '{}'::jsonb,
  event_key text not null unique,
  is_read boolean not null default false,
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists notifications_user_created_idx
  on public.notifications (user_id, created_at desc);
create index if not exists notifications_user_unread_idx
  on public.notifications (user_id, created_at desc) where is_read = false;

alter table public.notifications enable row level security;
drop policy if exists "Users can read own notifications" on public.notifications;
create policy "Users can read own notifications" on public.notifications
  for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists "Users can update own notification read state" on public.notifications;
create policy "Users can update own notification read state" on public.notifications
  for update to authenticated using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
revoke all on public.notifications from anon, public;
grant select on public.notifications to authenticated;
grant update (is_read, read_at) on public.notifications to authenticated;

create table if not exists public.device_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  token text not null unique,
  platform text not null check (platform in ('android','ios')),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now()
);
create index if not exists device_tokens_user_active_idx
  on public.device_tokens (user_id) where is_active = true;
alter table public.device_tokens enable row level security;
drop policy if exists "Users manage own device tokens" on public.device_tokens;
create policy "Users manage own device tokens" on public.device_tokens
  for all to authenticated using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
revoke all on public.device_tokens from anon, public;
grant select, insert, update, delete on public.device_tokens to authenticated;

create or replace function public.create_user_notification(
  p_user_id uuid,
  p_type text,
  p_title text,
  p_body text,
  p_data jsonb,
  p_event_key text
) returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.notifications(user_id, type, title, body, data, event_key)
  values (p_user_id, p_type, p_title, p_body, coalesce(p_data, '{}'::jsonb), p_event_key)
  on conflict (event_key) do nothing;
$$;
revoke all on function public.create_user_notification(uuid,text,text,text,jsonb,text) from public, anon, authenticated;

create or replace function public.notify_new_message()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_recipient uuid;
  v_product_id uuid;
begin
  select case when c.buyer_id = new.sender_id then c.seller_id else c.buyer_id end,
         c.product_id
    into v_recipient, v_product_id
  from public.conversations c
  where c.id = new.conversation_id
    and (c.buyer_id = new.sender_id or c.seller_id = new.sender_id);

  if v_recipient is not null then
    perform public.create_user_notification(
      v_recipient, 'new_message', 'رسالة جديدة',
      'لديك رسالة جديدة بخصوص أحد المنتجات',
      jsonb_build_object('conversation_id', new.conversation_id, 'product_id', v_product_id),
      'message:' || new.id::text
    );
  end if;
  return new;
end;
$$;
revoke all on function public.notify_new_message() from public, anon, authenticated;
drop trigger if exists trg_notify_new_message on public.messages;
create trigger trg_notify_new_message after insert on public.messages
for each row execute function public.notify_new_message();

create or replace function public.notify_offer_activity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_type text;
  v_title text;
  v_body text;
  v_recipient uuid;
begin
  if tg_op = 'INSERT' then
    v_type := 'new_offer'; v_title := 'عرض سعر جديد';
    v_body := 'وصلك عرض سعر جديد على أحد منتجاتك';
    v_recipient := new.seller_id;
  elsif new.status is distinct from old.status then
    if new.status = 'accepted' then
      v_type := 'offer_accepted'; v_title := 'تم قبول العرض'; v_body := 'تم قبول عرض السعر الذي قدمته';
    elsif new.status = 'rejected' then
      v_type := 'offer_rejected'; v_title := 'تم رفض العرض'; v_body := 'لم يتم قبول عرض السعر';
    else
      return new;
    end if;
    v_recipient := new.buyer_id;
  else
    return new;
  end if;
  perform public.create_user_notification(
    v_recipient, v_type, v_title, v_body,
    jsonb_build_object('offer_id', new.id, 'product_id', new.product_id),
    'offer:' || new.id::text || ':' || coalesce(new.status, 'created') || ':' || tg_op
  );
  return new;
end;
$$;
revoke all on function public.notify_offer_activity() from public, anon, authenticated;
drop trigger if exists trg_notify_offer_activity on public.product_offers;
create trigger trg_notify_offer_activity after insert or update of status on public.product_offers
for each row execute function public.notify_offer_activity();

create or replace function public.notify_order_activity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_type text;
  v_title text;
  v_body text;
  v_recipient uuid;
begin
  if tg_op = 'INSERT' then
    v_type := 'new_order'; v_title := 'طلب شراء جديد';
    v_body := 'لديك طلب شراء جديد لأحد منتجاتك';
    v_recipient := new.seller_id;
  elsif new.status is distinct from old.status then
    if new.status = 'accepted' then
      v_type := 'order_accepted'; v_title := 'تم قبول طلب الشراء'; v_body := 'وافق البائع على طلب الشراء';
      v_recipient := new.buyer_id;
    elsif new.status = 'rejected' then
      v_type := 'order_rejected'; v_title := 'تم رفض طلب الشراء'; v_body := 'لم يوافق البائع على طلب الشراء';
      v_recipient := new.buyer_id;
    else
      v_type := 'order_updated'; v_title := 'تحديث طلب الشراء'; v_body := 'تم تحديث حالة طلب الشراء';
      v_recipient := case when new.status in ('cancelled') then new.seller_id else new.buyer_id end;
    end if;
  else
    return new;
  end if;
  perform public.create_user_notification(
    v_recipient, v_type, v_title, v_body,
    jsonb_build_object('order_id', new.id, 'product_id', new.product_id),
    'order:' || new.id::text || ':' || coalesce(new.status, 'created') || ':' || tg_op
  );
  return new;
end;
$$;
revoke all on function public.notify_order_activity() from public, anon, authenticated;
drop trigger if exists trg_notify_order_activity on public.product_orders;
create trigger trg_notify_order_activity after insert or update of status on public.product_orders
for each row execute function public.notify_order_activity();

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'notifications'
  ) then
    alter publication supabase_realtime add table public.notifications;
  end if;
end $$;


-- ============================================================================
-- version: 20261114005302
-- name: add_seller_reviews_locations_and_verification
-- ============================================================================

-- 1) Verified-purchase seller reviews. Private table; public access is through a restricted view.
create table public.seller_reviews (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.product_orders(id) on delete restrict,
  buyer_id uuid not null references auth.users(id) on delete restrict,
  seller_id uuid not null references auth.users(id) on delete restrict,
  rating smallint not null check (rating between 1 and 5),
  comment text null check (comment is null or (char_length(btrim(comment)) between 1 and 1000)),
  status text not null default 'published' check (status in ('published', 'hidden')),
  created_at timestamptz not null default now(),
  constraint seller_reviews_distinct_parties check (buyer_id <> seller_id)
);

create index seller_reviews_seller_created_idx
  on public.seller_reviews (seller_id, created_at desc)
  where status = 'published';

alter table public.seller_reviews enable row level security;

revoke all on public.seller_reviews from anon, authenticated;
grant select, insert on public.seller_reviews to authenticated;
grant update (status) on public.seller_reviews to authenticated;

create policy "Review participants and admins can read review records"
on public.seller_reviews for select to authenticated
using (
  buyer_id = (select auth.uid())
  or seller_id = (select auth.uid())
  or ((select auth.jwt())->'app_metadata'->>'role') = 'admin'
);

create policy "Buyers can review their completed orders once"
on public.seller_reviews for insert to authenticated
with check (
  buyer_id = (select auth.uid())
  and status = 'published'
  and exists (
    select 1
    from public.product_orders o
    where o.id = order_id
      and o.buyer_id = (select auth.uid())
      and o.seller_id = seller_reviews.seller_id
      and o.status = 'completed'
  )
);

create policy "Admins can moderate seller reviews"
on public.seller_reviews for update to authenticated
using (((select auth.jwt())->'app_metadata'->>'role') = 'admin')
with check (((select auth.jwt())->'app_metadata'->>'role') = 'admin');

create view public.seller_public_reviews
with (security_barrier = true)
as
select id, seller_id, rating, comment, created_at
from public.seller_reviews
where status = 'published';

create view public.seller_review_summaries
with (security_barrier = true)
as
select seller_id,
       round(avg(rating)::numeric, 2) as average_rating,
       count(*)::bigint as review_count
from public.seller_reviews
where status = 'published'
group by seller_id;

grant select on public.seller_public_reviews to anon, authenticated;
grant select on public.seller_review_summaries to anon, authenticated;

-- 2) Optional public seller area. No street address, coordinates, phone, or precise location.
create table public.seller_public_locations (
  seller_id uuid primary key references auth.users(id) on delete cascade,
  governorate text not null check (char_length(btrim(governorate)) between 2 and 80),
  city text not null check (char_length(btrim(city)) between 2 and 100),
  area text null check (area is null or char_length(btrim(area)) between 2 and 100),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.seller_public_locations enable row level security;
revoke all on public.seller_public_locations from anon, authenticated;
grant select on public.seller_public_locations to anon, authenticated;
grant insert, update, delete on public.seller_public_locations to authenticated;

create policy "Public can read voluntarily published seller areas"
on public.seller_public_locations for select to anon, authenticated
using (true);

create policy "Members can publish their own public area"
on public.seller_public_locations for insert to authenticated
with check (seller_id = (select auth.uid()));

create policy "Members can update their own public area"
on public.seller_public_locations for update to authenticated
using (seller_id = (select auth.uid()))
with check (seller_id = (select auth.uid()));

create policy "Members can remove their own public area"
on public.seller_public_locations for delete to authenticated
using (seller_id = (select auth.uid()));

-- 3) Verification requests. Public users only see verified badge types through a safe view.
create table public.seller_verifications (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references auth.users(id) on delete cascade,
  verification_type text not null check (verification_type in ('identity', 'store')),
  status text not null default 'pending' check (status in ('pending', 'verified', 'rejected', 'revoked')),
  submitted_at timestamptz not null default now(),
  reviewed_at timestamptz null,
  reviewed_by uuid null references auth.users(id) on delete set null,
  updated_at timestamptz not null default now(),
  constraint seller_verifications_review_metadata_check
    check (
      (status = 'pending' and reviewed_at is null and reviewed_by is null)
      or (status <> 'pending' and reviewed_at is not null and reviewed_by is not null)
    )
);

create unique index seller_verifications_one_pending_idx
  on public.seller_verifications (seller_id, verification_type)
  where status = 'pending';

create index seller_verifications_verified_idx
  on public.seller_verifications (seller_id, verification_type)
  where status = 'verified';

alter table public.seller_verifications enable row level security;
revoke all on public.seller_verifications from anon, authenticated;
grant select, insert on public.seller_verifications to authenticated;
grant update (status, reviewed_at, reviewed_by, updated_at) on public.seller_verifications to authenticated;

create policy "Members and admins can read verification requests"
on public.seller_verifications for select to authenticated
using (
  seller_id = (select auth.uid())
  or ((select auth.jwt())->'app_metadata'->>'role') = 'admin'
);

create policy "Members can submit their own verification requests"
on public.seller_verifications for insert to authenticated
with check (
  seller_id = (select auth.uid())
  and status = 'pending'
  and reviewed_at is null
  and reviewed_by is null
);

create policy "Admins can review verification requests"
on public.seller_verifications for update to authenticated
using (((select auth.jwt())->'app_metadata'->>'role') = 'admin')
with check (
  ((select auth.jwt())->'app_metadata'->>'role') = 'admin'
  and reviewed_by = (select auth.uid())
  and reviewed_at is not null
  and status in ('verified', 'rejected', 'revoked', 'pending')
);

create view public.seller_public_badges
with (security_barrier = true)
as
select seller_id, verification_type as badge_type, reviewed_at as verified_at
from public.seller_verifications
where status = 'verified'
union all
select id as seller_id, 'phone'::text as badge_type, phone_confirmed_at as verified_at
from auth.users
where phone_confirmed_at is not null;

grant select on public.seller_public_badges to anon, authenticated;


-- ============================================================================
-- version: 20261114005320
-- name: secure_public_seller_views
-- ============================================================================

-- Make the public review view respect caller permissions and expose only safe columns.
drop view public.seller_public_reviews;
drop view public.seller_review_summaries;

create policy "Public can read published seller reviews"
on public.seller_reviews for select to anon, authenticated
using (status = 'published');

revoke all on public.seller_reviews from anon, authenticated;
grant select (id, seller_id, rating, comment, status, created_at) on public.seller_reviews to anon, authenticated;
grant insert on public.seller_reviews to authenticated;
grant update (status) on public.seller_reviews to authenticated;

create view public.seller_public_reviews
with (security_invoker = true, security_barrier = true)
as
select id, seller_id, rating, comment, created_at
from public.seller_reviews
where status = 'published';

create view public.seller_review_summaries
with (security_invoker = true, security_barrier = true)
as
select seller_id,
       round(avg(rating)::numeric, 2) as average_rating,
       count(*)::bigint as review_count
from public.seller_reviews
where status = 'published'
group by seller_id;

grant select on public.seller_public_reviews to anon, authenticated;
grant select on public.seller_review_summaries to anon, authenticated;

-- Expose only verified verification types; do not expose Auth user records or phone numbers.
drop view public.seller_public_badges;

create policy "Public can read verified seller badges"
on public.seller_verifications for select to anon, authenticated
using (status = 'verified');

revoke all on public.seller_verifications from anon, authenticated;
grant select (id, seller_id, verification_type, status, submitted_at, reviewed_at, updated_at)
  on public.seller_verifications to authenticated;
grant select (seller_id, verification_type, status, reviewed_at)
  on public.seller_verifications to anon;
grant insert on public.seller_verifications to authenticated;
grant update (status, reviewed_at, reviewed_by, updated_at) on public.seller_verifications to authenticated;

create view public.seller_public_badges
with (security_invoker = true, security_barrier = true)
as
select seller_id, verification_type as badge_type, reviewed_at as verified_at
from public.seller_verifications
where status = 'verified';

grant select on public.seller_public_badges to anon, authenticated;


-- ============================================================================
-- version: 20261114005332
-- name: tighten_seller_feature_write_permissions
-- ============================================================================

-- Tighten client write columns and make verification review transitions consistent.
revoke insert on public.seller_reviews from authenticated;
grant insert (order_id, buyer_id, seller_id, rating, comment)
  on public.seller_reviews to authenticated;

revoke insert on public.seller_verifications from authenticated;
grant insert (seller_id, verification_type)
  on public.seller_verifications to authenticated;

drop policy "Admins can review verification requests" on public.seller_verifications;
create policy "Admins can review verification requests"
on public.seller_verifications for update to authenticated
using (((select auth.jwt())->'app_metadata'->>'role') = 'admin')
with check (
  ((select auth.jwt())->'app_metadata'->>'role') = 'admin'
  and reviewed_by = (select auth.uid())
  and reviewed_at is not null
  and status in ('verified', 'rejected', 'revoked')
);

create or replace function public.set_seller_public_location_updated_at()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

revoke all on function public.set_seller_public_location_updated_at() from public, anon, authenticated;

create trigger trg_set_seller_public_location_updated_at
before update on public.seller_public_locations
for each row execute function public.set_seller_public_location_updated_at();


-- ============================================================================
-- version: 20261114005352
-- name: add_safe_phone_verified_public_badge
-- ============================================================================

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table public.seller_phone_badge_status (
  seller_id uuid primary key references auth.users(id) on delete cascade,
  verified_at timestamptz not null
);

alter table public.seller_phone_badge_status enable row level security;
revoke all on public.seller_phone_badge_status from anon, authenticated;
grant select on public.seller_phone_badge_status to anon, authenticated;

create policy "Public can read confirmed-phone badge status"
on public.seller_phone_badge_status for select to anon, authenticated
using (true);

create or replace function private.sync_seller_phone_badge_status()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.phone_confirmed_at is not null then
    insert into public.seller_phone_badge_status (seller_id, verified_at)
    values (new.id, new.phone_confirmed_at)
    on conflict (seller_id)
    do update set verified_at = excluded.verified_at;
  else
    delete from public.seller_phone_badge_status
    where seller_id = new.id;
  end if;
  return new;
end;
$$;

revoke all on function private.sync_seller_phone_badge_status() from public, anon, authenticated;

create trigger trg_sync_seller_phone_badge_status
after insert or update of phone_confirmed_at on auth.users
for each row execute function private.sync_seller_phone_badge_status();

insert into public.seller_phone_badge_status (seller_id, verified_at)
select id, phone_confirmed_at
from auth.users
where phone_confirmed_at is not null
on conflict (seller_id)
do update set verified_at = excluded.verified_at;

create or replace view public.seller_public_badges
with (security_invoker = true, security_barrier = true)
as
select seller_id, verification_type as badge_type, reviewed_at as verified_at
from public.seller_verifications
where status = 'verified'
union all
select seller_id, 'phone'::text as badge_type, verified_at
from public.seller_phone_badge_status;

grant select on public.seller_public_badges to anon, authenticated;


-- ============================================================================
-- version: 20261114155346
-- name: create_store_media_bucket_and_owner_policies
-- ============================================================================

insert into storage.buckets (
  id,
  name,
  public,
  file_size_limit,
  allowed_mime_types
)
values (
  'store-media',
  'store-media',
  true,
  10485760,
  array['image/jpeg', 'image/png', 'image/webp']::text[]
);

create policy "Store owners can upload their store media"
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'store-media'
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and exists (
    select 1
    from public.stores s
    where s.id::text = (storage.foldername(name))[2]
      and s.owner_id = (select auth.uid())
  )
);

create policy "Store owners can view their store media metadata"
on storage.objects
for select
to authenticated
using (
  bucket_id = 'store-media'
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and exists (
    select 1
    from public.stores s
    where s.id::text = (storage.foldername(name))[2]
      and s.owner_id = (select auth.uid())
  )
);

create policy "Store owners can update their store media"
on storage.objects
for update
to authenticated
using (
  bucket_id = 'store-media'
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and exists (
    select 1
    from public.stores s
    where s.id::text = (storage.foldername(name))[2]
      and s.owner_id = (select auth.uid())
  )
)
with check (
  bucket_id = 'store-media'
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and exists (
    select 1
    from public.stores s
    where s.id::text = (storage.foldername(name))[2]
      and s.owner_id = (select auth.uid())
  )
);

create policy "Store owners can delete their store media"
on storage.objects
for delete
to authenticated
using (
  bucket_id = 'store-media'
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and exists (
    select 1
    from public.stores s
    where s.id::text = (storage.foldername(name))[2]
      and s.owner_id = (select auth.uid())
  )
);


-- ============================================================================
-- version: 20261119143237
-- name: align_seller_categories_with_kenza_sections
-- ============================================================================

alter table public.stores
  drop constraint if exists stores_store_type_check;
alter table public.stores
  add constraint stores_store_type_check
  check (store_type = any (array[
    'wekala_markets',
    'social_stores',
    'kenza_stock',
    'local_brands',
    'wekala_corner',
    'online_store',
    'individual_seller',
    'physical_shop'
  ]::text[]));

alter table public.pro_seller_requests
  drop constraint if exists pro_seller_requests_store_type_check;
alter table public.pro_seller_requests
  add constraint pro_seller_requests_store_type_check
  check (store_type = any (array[
    'wekala_markets',
    'social_stores',
    'kenza_stock',
    'local_brands',
    'wekala_corner',
    'online_store',
    'individual_seller',
    'physical_shop'
  ]::text[]));

create or replace function public.submit_pro_seller_request(
  p_store_name text,
  p_store_type text,
  p_store_description text default null
)
returns uuid
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_user_id uuid := auth.uid();
  v_request_id uuid;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;
  if char_length(btrim(coalesce(p_store_name,''))) not between 2 and 100 then
    raise exception 'Store name must be between 2 and 100 characters';
  end if;
  if p_store_type not in (
    'wekala_markets',
    'social_stores',
    'kenza_stock',
    'local_brands',
    'wekala_corner',
    'online_store',
    'individual_seller',
    'physical_shop'
  ) then
    raise exception 'Invalid store type';
  end if;
  if p_store_description is not null and char_length(btrim(p_store_description)) > 1000 then
    raise exception 'Store description is too long';
  end if;
  if exists (
    select 1 from public.account_roles r
    where r.user_id=v_user_id and r.role='pro_seller' and r.is_active
  ) then
    raise exception 'Account is already a Pro Seller';
  end if;
  if exists (select 1 from public.stores s where s.owner_id=v_user_id) then
    raise exception 'A store already exists for this account';
  end if;
  insert into public.pro_seller_requests(
    user_id, requested_store_name, store_type, store_description
  )
  values (
    v_user_id, btrim(p_store_name), p_store_type,
    nullif(btrim(p_store_description),'')
  )
  returning id into v_request_id;
  return v_request_id;
end;
$function$;


-- ============================================================================
-- version: 20261119235730
-- name: add_messages_to_realtime_publication
-- ============================================================================
ALTER PUBLICATION supabase_realtime ADD TABLE public.messages;

-- ============================================================================
-- version: 20261120234313
-- name: fix_product_message_read_rls_for_seller
-- ============================================================================

DROP POLICY IF EXISTS "Conversation participants can read messages" ON public.messages;

CREATE POLICY "Conversation participants can read messages"
ON public.messages
FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.conversations c
    JOIN public.products p
      ON p.id = c.product_id
     AND p.owner_id = c.seller_id
    WHERE c.id = messages.conversation_id
      AND c.seller_id = (SELECT auth.uid())
  )
  OR
  EXISTS (
    SELECT 1
    FROM public.conversations c
    JOIN public.products p
      ON p.id = c.product_id
     AND p.owner_id = c.seller_id
    JOIN public.profiles buyer
      ON buyer.id = c.buyer_id
    WHERE c.id = messages.conversation_id
      AND c.buyer_id = (SELECT auth.uid())
      AND (
        p.audience = 'all'
        OR (p.audience = 'women_only' AND buyer.gender = 'female')
        OR (p.audience = 'men_only' AND buyer.gender = 'male')
      )
  )
);


-- ============================================================================
-- version: 20261120234758
-- name: fix_product_message_insert_rls_for_seller
-- ============================================================================

DROP POLICY IF EXISTS "Participants can send messages as themselves" ON public.messages;

CREATE POLICY "Participants can send messages as themselves"
ON public.messages
FOR INSERT
TO authenticated
WITH CHECK (
  sender_id = (SELECT auth.uid())
  AND (
    EXISTS (
      SELECT 1
      FROM public.conversations c
      JOIN public.products p
        ON p.id = c.product_id
       AND p.owner_id = c.seller_id
      WHERE c.id = messages.conversation_id
        AND c.seller_id = (SELECT auth.uid())
    )
    OR
    EXISTS (
      SELECT 1
      FROM public.conversations c
      JOIN public.products p
        ON p.id = c.product_id
       AND p.owner_id = c.seller_id
      JOIN public.profiles buyer
        ON buyer.id = c.buyer_id
      WHERE c.id = messages.conversation_id
        AND c.buyer_id = (SELECT auth.uid())
        AND (
          p.audience = 'all'
          OR (p.audience = 'women_only' AND buyer.gender = 'female')
          OR (p.audience = 'men_only' AND buyer.gender = 'male')
        )
    )
  )
);


-- ============================================================================
-- version: 20261127150719
-- name: tighten_anonymous_storage_table_grants
-- ============================================================================
REVOKE ALL PRIVILEGES ON TABLE storage.objects FROM anon;
REVOKE ALL PRIVILEGES ON TABLE storage.buckets FROM anon;
GRANT SELECT ON TABLE storage.objects TO anon;
GRANT SELECT ON TABLE storage.buckets TO anon;

-- ============================================================================
-- version: 20261127190039
-- name: secure_kenza_push_webhook_credential
-- ============================================================================

do $$
declare
  v_headers jsonb;
  v_apikey text;
begin
  select (regexp_match(pg_get_triggerdef(t.oid), $re$'POST', '(.*)', '\{\}'$re$))[1]::jsonb
    into v_headers
  from pg_trigger t
  join pg_class c on c.oid = t.tgrelid
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public'
    and c.relname = 'notifications'
    and t.tgname = 'push_notifications_insert'
    and not t.tgisinternal;

  if v_headers is null or not (v_headers ? 'apikey') then
    raise exception 'Could not safely extract the existing webhook API key';
  end if;

  v_apikey := v_headers ->> 'apikey';
  if v_apikey is null or length(v_apikey) < 20 then
    raise exception 'Existing webhook API key is missing or invalid';
  end if;

  if not exists (select 1 from vault.decrypted_secrets where name = 'kenza_push_webhook_apikey') then
    perform vault.create_secret(v_apikey, 'kenza_push_webhook_apikey', 'API key used only by the notifications push trigger');
  end if;
end
$$;

create or replace function public.dispatch_kenza_push_notification()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, vault, net
as $function$
declare
  v_apikey text;
begin
  select decrypted_secret into v_apikey
  from vault.decrypted_secrets
  where name = 'kenza_push_webhook_apikey'
  limit 1;

  if v_apikey is null then
    raise exception 'Kenza push webhook credential is not configured in Vault';
  end if;

  perform net.http_post(
    url := 'https://mxdcfewkajwvtwtjoeia.supabase.co/functions/v1/send-push-notification',
    body := jsonb_build_object('type', 'INSERT', 'table', 'notifications', 'schema', 'public', 'record', to_jsonb(NEW), 'old_record', null),
    headers := jsonb_build_object('Content-Type', 'application/json', 'apikey', v_apikey),
    timeout_milliseconds := 10000
  );
  return NEW;
end;
$function$;

revoke all on function public.dispatch_kenza_push_notification() from public, anon, authenticated;
drop trigger if exists push_notifications_insert on public.notifications;
create trigger push_notifications_insert
after insert on public.notifications
for each row execute function public.dispatch_kenza_push_notification();


-- ============================================================================
-- version: 20261127190223
-- name: add_idempotent_push_delivery_ledger
-- ============================================================================

create table if not exists public.push_notification_deliveries (
  notification_id uuid not null references public.notifications(id) on delete cascade,
  device_token_id uuid not null references public.device_tokens(id) on delete cascade,
  status text not null default 'processing' check (status in ('processing','sent','failed')),
  attempts integer not null default 1 check (attempts > 0),
  claimed_at timestamptz not null default now(),
  sent_at timestamptz,
  last_error text,
  primary key (notification_id, device_token_id)
);

alter table public.push_notification_deliveries enable row level security;
revoke all on public.push_notification_deliveries from anon, authenticated;
grant all on public.push_notification_deliveries to service_role;

create or replace function public.claim_push_notification_delivery(
  p_notification_id uuid,
  p_device_token_id uuid
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_claimed boolean := false;
begin
  insert into public.push_notification_deliveries
    (notification_id, device_token_id, status, attempts, claimed_at, sent_at, last_error)
  values
    (p_notification_id, p_device_token_id, 'processing', 1, now(), null, null)
  on conflict (notification_id, device_token_id)
  do update set
    status = 'processing',
    attempts = public.push_notification_deliveries.attempts + 1,
    claimed_at = now(),
    sent_at = null,
    last_error = null
  where public.push_notification_deliveries.status = 'failed'
     or (
       public.push_notification_deliveries.status = 'processing'
       and public.push_notification_deliveries.claimed_at < now() - interval '5 minutes'
     )
  returning true into v_claimed;

  return coalesce(v_claimed, false);
end;
$function$;

create or replace function public.finish_push_notification_delivery(
  p_notification_id uuid,
  p_device_token_id uuid,
  p_success boolean,
  p_error text default null
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
begin
  update public.push_notification_deliveries
  set status = case when p_success then 'sent' else 'failed' end,
      sent_at = case when p_success then now() else null end,
      last_error = case when p_success then null else left(coalesce(p_error, 'Unknown FCM error'), 500) end
  where notification_id = p_notification_id
    and device_token_id = p_device_token_id
    and status = 'processing';
end;
$function$;

revoke all on function public.claim_push_notification_delivery(uuid, uuid) from public, anon, authenticated;
revoke all on function public.finish_push_notification_delivery(uuid, uuid, boolean, text) from public, anon, authenticated;
grant execute on function public.claim_push_notification_delivery(uuid, uuid) to service_role;
grant execute on function public.finish_push_notification_delivery(uuid, uuid, boolean, text) to service_role;


