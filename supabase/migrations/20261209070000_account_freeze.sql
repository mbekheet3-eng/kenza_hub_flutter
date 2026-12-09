-- Temporary account freeze: hide the member and their published products
-- until the owner signs in and explicitly unfreezes the account.
alter table public.profiles
  add column if not exists frozen_at timestamptz;
alter table public.profiles
  drop constraint if exists profiles_account_status_check;
alter table public.profiles
  add constraint profiles_account_status_check
  check (account_status in ('active','frozen','deletion_requested','deleted'));

alter table public.products
  add column if not exists frozen_by_account boolean not null default false;

create or replace function public.freeze_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  update public.profiles
     set account_status = 'frozen', frozen_at = now()
   where id = v_user and account_status = 'active';
  if not found then raise exception 'Account cannot be frozen'; end if;
  update public.products
     set status = 'archived', frozen_by_account = true
   where owner_id = v_user and status = 'published';
  update public.device_tokens
     set is_active = false, updated_at = now()
   where user_id = v_user;
end;
$$;
revoke all on function public.freeze_my_account() from public;
grant execute on function public.freeze_my_account() to authenticated;

create or replace function public.unfreeze_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  update public.profiles
     set account_status = 'active', frozen_at = null
   where id = v_user and account_status = 'frozen';
  if not found then raise exception 'Account is not frozen'; end if;
  update public.products
     set status = 'published', frozen_by_account = false
   where owner_id = v_user and frozen_by_account = true;
end;
$$;
revoke all on function public.unfreeze_my_account() from public;
grant execute on function public.unfreeze_my_account() to authenticated;
