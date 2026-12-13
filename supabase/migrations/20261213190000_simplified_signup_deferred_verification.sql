-- Simplified entry: email + OTP first. Profile/verification data
-- (name, privacy consent, date of birth 18+, gender) is deferred until
-- the first buy/sell/offer, enforced by the guard triggers below.

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_policy text := coalesce(nullif(new.raw_user_meta_data ->> 'privacy_policy_version',''), '2026-12-08');
  v_app text := coalesce(nullif(new.raw_user_meta_data ->> 'app_version',''), 'unknown');
  v_privacy boolean := coalesce(new.raw_user_meta_data ->> 'privacy_consent','') = 'true';
  v_adult boolean := coalesce(new.raw_user_meta_data ->> 'adult_confirmed','') = 'true';
  v_marketing boolean := coalesce(new.raw_user_meta_data ->> 'marketing_consent','') = 'true';
  v_gender text := nullif(pg_catalog.btrim(new.raw_user_meta_data ->> 'gender'), '');
begin
  -- No declarations are required at signup any more (email OTP, OAuth and
  -- password signup alike). Whatever was declared is recorded; the rest
  -- is collected at first transaction and enforced by
  -- guard_verified_actor() below.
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
    set adult_confirmed = excluded.adult_confirmed or public.profiles.adult_confirmed,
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
$function$;

create or replace function public.profile_is_verified(p_user uuid)
returns boolean
language sql
stable
security definer
set search_path to ''
as $$
  select exists (
    select 1
    from public.profiles pr
    where pr.id = p_user
      and pr.adult_confirmed
      and pr.date_of_birth is not null
      and nullif(pg_catalog.btrim(coalesce(pr.display_name,'')),'') is not null
      and pr.gender in ('male','female')
      and exists (
        select 1 from public.user_consents c
        where c.user_id = p_user
          and c.consent_type = 'privacy'
          and c.withdrawn_at is null
      )
  );
$$;

-- Actor is whoever is authenticated; service-role/system writes
-- (auth.uid() is null) are not blocked.
create or replace function public.guard_verified_actor()
returns trigger
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_actor uuid := auth.uid();
begin
  if v_actor is not null and not public.profile_is_verified(v_actor) then
    raise exception 'profile_incomplete: complete verification before buying or selling'
      using errcode = 'P0001';
  end if;
  return new;
end;
$function$;

drop trigger if exists guard_verified_product_publish on public.products;
create trigger guard_verified_product_publish
  before insert or update of status on public.products
  for each row
  when (new.status = 'published')
  execute function public.guard_verified_actor();

drop trigger if exists guard_verified_offer on public.product_offers;
create trigger guard_verified_offer
  before insert on public.product_offers
  for each row execute function public.guard_verified_actor();

drop trigger if exists guard_verified_order on public.product_orders;
create trigger guard_verified_order
  before insert on public.product_orders
  for each row execute function public.guard_verified_actor();

drop trigger if exists guard_verified_bundle_order on public.bundle_orders;
create trigger guard_verified_bundle_order
  before insert on public.bundle_orders
  for each row execute function public.guard_verified_actor();
