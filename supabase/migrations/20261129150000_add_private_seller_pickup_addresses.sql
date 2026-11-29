-- Private seller pickup addresses. These are never public profile fields.
create table if not exists public.seller_pickup_addresses (
  user_id uuid primary key references auth.users(id) on delete cascade,
  address text not null check (char_length(btrim(address)) between 5 and 500),
  landmark text null check (landmark is null or char_length(btrim(landmark)) <= 200),
  contact_phone text not null check (char_length(btrim(contact_phone)) between 8 and 30),
  pickup_instructions text null check (pickup_instructions is null or char_length(btrim(pickup_instructions)) <= 500),
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.seller_pickup_addresses enable row level security;

grant select, insert, update, delete on public.seller_pickup_addresses to authenticated;

create policy "Members can read their own seller pickup address"
  on public.seller_pickup_addresses for select to authenticated
  using ((select auth.uid()) = user_id);

create policy "Members can create their own seller pickup address"
  on public.seller_pickup_addresses for insert to authenticated
  with check ((select auth.uid()) = user_id);

create policy "Members can update their own seller pickup address"
  on public.seller_pickup_addresses for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

create policy "Members can delete their own seller pickup address"
  on public.seller_pickup_addresses for delete to authenticated
  using ((select auth.uid()) = user_id);

comment on table public.seller_pickup_addresses is
  'Private seller courier pickup address. Not exposed on public seller profiles.';
