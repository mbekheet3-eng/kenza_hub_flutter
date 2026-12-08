-- First-login consent for OAuth and existing users.
-- Adds date_of_birth, an atomic consent RPC, and column-level hardening so
-- adult/DOB/status can only change through the RPC, not direct PostgREST.
begin;

alter table public.profiles
  add column if not exists date_of_birth date;

alter table public.profiles
  drop constraint if exists profiles_date_of_birth_sane;
alter table public.profiles
  add constraint profiles_date_of_birth_sane
  check (date_of_birth is null or (date_of_birth > date '1900-01-01' and date_of_birth <= current_date));

create or replace function public.complete_first_login_consent(
  p_date_of_birth date,
  p_policy_version text,
  p_app_version text,
  p_marketing_consent boolean default false
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;
  if p_policy_version is null or length(trim(p_policy_version)) = 0
     or p_app_version is null or length(trim(p_app_version)) = 0 then
    raise exception 'Policy and app version are required';
  end if;
  if p_date_of_birth is null
     or p_date_of_birth > (current_date - interval '18 years')::date then
    raise exception 'يجب أن يكون عمرك ١٨ سنة أو أكثر لإنشاء حساب، أو الحصول على موافقة ولي الأمر.';
  end if;

  update public.profiles
     set date_of_birth = p_date_of_birth,
         adult_confirmed = true
   where id = v_user_id;
  if not found then
    insert into public.profiles (id, date_of_birth, adult_confirmed)
    values (v_user_id, p_date_of_birth, true);
  end if;

  if not exists (
    select 1 from public.user_consents
     where user_id = v_user_id
       and consent_type = 'privacy'
       and policy_version = p_policy_version
       and withdrawn_at is null
  ) then
    insert into public.user_consents
      (user_id, consent_type, policy_version, app_version, screen_name)
    values (v_user_id, 'privacy', p_policy_version, p_app_version, 'first_login');
  end if;

  if coalesce(p_marketing_consent, false) and not exists (
    select 1 from public.user_consents
     where user_id = v_user_id
       and consent_type = 'marketing'
       and withdrawn_at is null
  ) then
    insert into public.user_consents
      (user_id, consent_type, policy_version, app_version, screen_name)
    values (v_user_id, 'marketing', p_policy_version, p_app_version, 'first_login');
  end if;
end;
$$;

revoke all on function public.complete_first_login_consent(date, text, text, boolean) from public, anon;
grant execute on function public.complete_first_login_consent(date, text, text, boolean) to authenticated;

-- Column-level hardening: clients may edit only display fields and gender.
revoke insert, update on public.profiles from authenticated;
grant insert (id, display_name, avatar_url, gender) on public.profiles to authenticated;
grant update (display_name, avatar_url, gender) on public.profiles to authenticated;

commit;
