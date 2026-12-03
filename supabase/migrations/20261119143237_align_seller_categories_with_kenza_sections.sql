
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
