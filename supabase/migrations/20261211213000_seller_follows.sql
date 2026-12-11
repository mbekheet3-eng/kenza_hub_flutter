-- Server-side seller follows with new-product notifications.
-- Applied to TEST first; PROD needs the owner's explicit approval.
-- Until then the client keeps the on-device followed_sellers list.

create table if not exists public.seller_follows (
  follower_id uuid not null references auth.users(id) on delete cascade,
  seller_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (follower_id, seller_id),
  check (follower_id <> seller_id)
);
create index if not exists seller_follows_seller_idx
  on public.seller_follows (seller_id, created_at desc);
alter table public.seller_follows enable row level security;
drop policy if exists "Users manage their own follows" on public.seller_follows;
create policy "Users manage their own follows"
  on public.seller_follows for all to authenticated
  using ((select auth.uid()) = follower_id)
  with check ((select auth.uid()) = follower_id);
-- Follower counts are public (no identities): a definer RPC counts
-- without exposing who follows whom.
revoke all on public.seller_follows from public, anon;
grant select, insert, delete on public.seller_follows to authenticated;

create or replace function public.get_seller_follower_count(p_seller_id uuid)
returns integer
language sql
security definer
set search_path = ''
as $$
  select count(*)::integer from public.seller_follows
   where seller_id = p_seller_id;
$$;
revoke all on function public.get_seller_follower_count(uuid) from public;
grant execute on function public.get_seller_follower_count(uuid)
  to anon, authenticated;

-- Notify followers when a listing actually goes live (draft ->
-- published only, so renew/unhide does not spam followers).
create or replace function public.notify_followers_new_product()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.status = 'draft' and new.status = 'published' then
    insert into public.notifications (user_id, type, title, body, data, event_key)
    select f.follower_id,
           'new_product_from_seller',
           'منتج جديد من بائع بتتابعه',
           'نزل إعلان جديد: «' || new.title || '»',
           jsonb_build_object('product_id', new.id, 'seller_id', new.owner_id),
           'product:' || new.id::text || ':follower:' || f.follower_id::text
      from public.seller_follows f
     where f.seller_id = new.owner_id
    on conflict (event_key) do nothing;
  end if;
  return new;
end;
$$;
revoke all on function public.notify_followers_new_product()
  from public, anon, authenticated;
drop trigger if exists trg_notify_followers_new_product on public.products;
create trigger trg_notify_followers_new_product
  after update of status on public.products
  for each row execute function public.notify_followers_new_product();
