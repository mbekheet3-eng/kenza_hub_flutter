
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
