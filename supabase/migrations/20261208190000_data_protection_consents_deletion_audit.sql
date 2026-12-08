-- Kenza data protection: consent history, age confirmation, deletion requests and admin access audit.
alter table public.profiles
  add column if not exists adult_confirmed boolean not null default false,
  add column if not exists account_status text not null default 'active'
    check (account_status in ('active','deletion_requested','deleted')),
  add column if not exists deletion_requested_at timestamptz;

create table if not exists public.user_consents (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  consent_type text not null check (consent_type in ('privacy','marketing')),
  policy_version text not null,
  app_version text not null,
  accepted_at timestamptz not null default now(),
  withdrawn_at timestamptz,
  screen_name text not null,
  created_at timestamptz not null default now(),
  constraint user_consents_withdrawal_order check (withdrawn_at is null or withdrawn_at >= accepted_at)
);
create index if not exists user_consents_user_type_idx
  on public.user_consents(user_id, consent_type, accepted_at desc);
alter table public.user_consents enable row level security;
revoke all on public.user_consents from anon, authenticated;
grant select on public.user_consents to authenticated;
create policy "Members read own consent history" on public.user_consents
  for select to authenticated using (user_id = (select auth.uid()));

create or replace function public.withdraw_marketing_consent()
returns void language plpgsql security definer set search_path = ''
as $$
declare v_user uuid := auth.uid();
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  update public.user_consents
     set withdrawn_at = now()
   where user_id = v_user and consent_type = 'marketing' and withdrawn_at is null;
end;
$$;
revoke all on function public.withdraw_marketing_consent() from public, anon;
grant execute on function public.withdraw_marketing_consent() to authenticated;

-- Re-opt-in from settings: inserts a fresh marketing consent row.
create or replace function public.grant_marketing_consent(
  p_policy_version text, p_app_version text
) returns void language plpgsql security definer set search_path = ''
as $$
declare v_user uuid := auth.uid();
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if exists (select 1 from public.user_consents
             where user_id = v_user and consent_type = 'marketing'
               and withdrawn_at is null) then
    return;
  end if;
  insert into public.user_consents(user_id,consent_type,policy_version,app_version,screen_name)
  values(v_user,'marketing',p_policy_version,p_app_version,'data_protection_settings');
end;
$$;
revoke all on function public.grant_marketing_consent(text,text) from public, anon;
grant execute on function public.grant_marketing_consent(text,text) to authenticated;

create table if not exists public.account_deletion_requests (
  id uuid primary key default gen_random_uuid(),
  -- Keep the request evidence after the Auth user is deleted.
  user_id uuid not null,
  requested_at timestamptz not null default now(),
  status text not null default 'pending'
    check (status in ('pending','processing','completed','rejected')),
  processed_at timestamptz,
  processing_note text,
  created_at timestamptz not null default now()
);
create unique index if not exists one_pending_account_deletion_per_user
  on public.account_deletion_requests(user_id) where status in ('pending','processing');
alter table public.account_deletion_requests enable row level security;
revoke all on public.account_deletion_requests from anon, authenticated;
grant select on public.account_deletion_requests to authenticated;
create policy "Members read own deletion requests" on public.account_deletion_requests
  for select to authenticated using (user_id = (select auth.uid()));

create or replace function public.request_account_deletion()
returns uuid language plpgsql security definer set search_path = ''
as $$
declare v_user uuid := auth.uid(); v_request uuid;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if exists (select 1 from public.account_deletion_requests
             where user_id = v_user and status in ('pending','processing')) then
    raise exception 'An account deletion request is already active';
  end if;
  insert into public.account_deletion_requests(user_id) values(v_user)
    returning id into v_request;
  update public.profiles
     set account_status = 'deletion_requested', deletion_requested_at = now()
   where id = v_user;
  update public.products set status = 'archived' where owner_id = v_user;
  update public.device_tokens set is_active = false, updated_at = now() where user_id = v_user;
  return v_request;
end;
$$;
revoke all on function public.request_account_deletion() from public, anon;
grant execute on function public.request_account_deletion() to authenticated;

create table if not exists public.admin_user_data_access_log (
  id uuid primary key default gen_random_uuid(),
  -- UUID snapshots intentionally have no Auth FK so audit history survives account deletion.
  admin_user_id uuid not null,
  subject_user_id uuid not null,
  action text not null check (action in ('view','export')),
  reason text not null check (char_length(btrim(reason)) between 3 and 500),
  accessed_at timestamptz not null default now()
);
create index if not exists admin_user_data_access_subject_time_idx
  on public.admin_user_data_access_log(subject_user_id, accessed_at desc);
alter table public.admin_user_data_access_log enable row level security;
revoke all on public.admin_user_data_access_log from anon, authenticated;
grant select on public.admin_user_data_access_log to authenticated;
create policy "Admins read access audit" on public.admin_user_data_access_log
  for select to authenticated using (public.is_kenza_admin());

create or replace function public.log_admin_user_data_access(
  p_subject_user_id uuid, p_action text, p_reason text
) returns void language plpgsql security definer set search_path = ''
as $$
declare v_admin uuid := auth.uid();
begin
  if v_admin is null or not public.is_kenza_admin() then
    raise exception 'Admin access required';
  end if;
  if p_action not in ('view','export') then raise exception 'Invalid action'; end if;
  if p_reason is null or char_length(btrim(p_reason)) not between 3 and 500 then
    raise exception 'A reason between 3 and 500 characters is required';
  end if;
  insert into public.admin_user_data_access_log(admin_user_id,subject_user_id,action,reason)
  values(v_admin,p_subject_user_id,p_action,btrim(p_reason));
end;
$$;
revoke all on function public.log_admin_user_data_access(uuid,text,text) from public, anon;
grant execute on function public.log_admin_user_data_access(uuid,text,text) to authenticated;

-- Signup metadata is written by the existing AuthService before email verification.
-- The trigger uses database time for the consent evidence.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare
  v_policy text := coalesce(nullif(new.raw_user_meta_data ->> 'privacy_policy_version',''), '2026-12-08');
  v_app text := coalesce(nullif(new.raw_user_meta_data ->> 'app_version',''), 'unknown');
  v_privacy boolean := coalesce(new.raw_user_meta_data ->> 'privacy_consent','') = 'true';
  v_adult boolean := coalesce(new.raw_user_meta_data ->> 'adult_confirmed','') = 'true';
  v_marketing boolean := coalesce(new.raw_user_meta_data ->> 'marketing_consent','') = 'true';
  v_gender text := nullif(pg_catalog.btrim(new.raw_user_meta_data ->> 'gender'), '');
  v_provider text := coalesce(new.raw_app_meta_data ->> 'provider', 'email');
begin
  -- Email signup carries the consent/age declarations in metadata and they
  -- are mandatory. OAuth (Google/Apple) users never saw the signup screen,
  -- so their profile is created without declarations; the app must collect
  -- privacy consent + age confirmation after first OAuth sign-in before
  -- this migration is relied on for those accounts (owner decision pending).
  if v_provider = 'email' and (not v_privacy or not v_adult) then
    raise exception 'Required signup declarations are missing';
  end if;

  if v_gender is not null and v_gender not in ('male','female') then
    raise exception 'Invalid member gender';
  end if;

  insert into public.profiles(id,display_name,avatar_url,gender,adult_confirmed)
  values (
    new.id,
    nullif(pg_catalog.btrim(new.raw_user_meta_data ->> 'display_name'),''),
    nullif(pg_catalog.btrim(new.raw_user_meta_data ->> 'avatar_url'),''),
    v_gender,
    v_adult
  ) on conflict (id) do update
    set adult_confirmed = excluded.adult_confirmed,
        gender = coalesce(excluded.gender, public.profiles.gender);

  if v_privacy then
    insert into public.user_consents(user_id,consent_type,policy_version,app_version,screen_name)
    values(new.id,'privacy',v_policy,v_app,'signup');
  end if;
  if v_marketing then
    insert into public.user_consents(user_id,consent_type,policy_version,app_version,screen_name)
    values(new.id,'marketing',v_policy,v_app,'signup');
  end if;
  return new;
end;
$$;
revoke all on function public.handle_new_user() from public, anon, authenticated;
grant execute on function public.handle_new_user() to supabase_auth_admin;


-- Hide public member cards as soon as an account deletion request is accepted.
create or replace function public.is_active_member_profile(p_user_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = p_user_id and p.account_status = 'active'
  );
$$;
revoke all on function public.is_active_member_profile(uuid) from public;
grant execute on function public.is_active_member_profile(uuid) to anon, authenticated;

drop policy if exists "Public member profiles are readable by everyone" on public.member_public_profiles;
create policy "Active members public profiles are readable"
on public.member_public_profiles for select to anon, authenticated
using (public.is_active_member_profile(id));
