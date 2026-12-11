-- Server-side buyer state: saved searches, hidden finished transactions,
-- and a database-enforced daily offer limit.
--
-- Applied to TEST first. PROD application needs the owner's explicit
-- approval; until then the client falls back to on-device storage when
-- these tables are absent, so shipping the client first is safe.
-- The daily offer limit itself needs no new table: it counts the buyer's
-- real product_offers rows for the current Africa/Cairo day, and the
-- trigger below enforces it even if a client is bypassed.

create table if not exists public.saved_searches (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  query text not null check (char_length(trim(query)) between 1 and 200),
  created_at timestamptz not null default now()
);
create unique index if not exists saved_searches_user_query_unique
  on public.saved_searches (user_id, query);
create index if not exists saved_searches_user_created_idx
  on public.saved_searches (user_id, created_at desc);
alter table public.saved_searches enable row level security;
drop policy if exists "Users manage their own saved searches" on public.saved_searches;
create policy "Users manage their own saved searches"
  on public.saved_searches for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
revoke all on public.saved_searches from public, anon;
grant select, insert, update, delete on public.saved_searches to authenticated;

create table if not exists public.hidden_finished_transactions (
  user_id uuid not null references auth.users(id) on delete cascade,
  transaction_kind text not null check (transaction_kind in ('offer', 'order', 'bundle')),
  transaction_id uuid not null,
  created_at timestamptz not null default now(),
  primary key (user_id, transaction_kind, transaction_id)
);
alter table public.hidden_finished_transactions enable row level security;
drop policy if exists "Users manage their own hidden finished transactions"
  on public.hidden_finished_transactions;
create policy "Users manage their own hidden finished transactions"
  on public.hidden_finished_transactions for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
revoke all on public.hidden_finished_transactions from public, anon;
grant select, insert, delete on public.hidden_finished_transactions to authenticated;

-- Daily offer limit: at most 25 offers per buyer per Africa/Cairo day.
-- Mirrors the client-side limit so the two never disagree.
create or replace function public.enforce_daily_offer_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count integer;
begin
  select count(*) into v_count
  from public.product_offers
  where buyer_id = new.buyer_id
    and (created_at at time zone 'Africa/Cairo')::date
        = (now() at time zone 'Africa/Cairo')::date;
  if v_count >= 25 then
    raise exception 'daily_offer_limit_reached' using errcode = '23514';
  end if;
  return new;
end;
$$;
revoke all on function public.enforce_daily_offer_limit() from public, anon, authenticated;

drop trigger if exists product_offers_daily_limit on public.product_offers;
create trigger product_offers_daily_limit
  before insert on public.product_offers
  for each row execute function public.enforce_daily_offer_limit();
