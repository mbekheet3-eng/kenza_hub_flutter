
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
