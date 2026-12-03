alter table public.product_offers
  add column if not exists delivery_service_area_id uuid references public.service_areas(id),
  add column if not exists delivery_address text,
  add column if not exists delivery_landmark text,
  add column if not exists delivery_latitude double precision,
  add column if not exists delivery_longitude double precision,
  add column if not exists delivery_road_distance_km numeric(7,2);

alter table public.product_offers
  add constraint product_offers_delivery_snapshot_check
  check (
    (delivery_service_area_id is null and delivery_address is null and delivery_latitude is null
      and delivery_longitude is null and delivery_road_distance_km is null)
    or
    (delivery_service_area_id is not null and delivery_address is not null
      and char_length(btrim(delivery_address)) between 5 and 500
      and delivery_latitude is not null and delivery_latitude between -90 and 90
      and delivery_longitude is not null and delivery_longitude between -180 and 180
      and delivery_road_distance_km is not null and delivery_road_distance_km > 0)
  );

create or replace function public.accept_product_offer_with_delivery(
  p_offer_id uuid,
  p_actor_id uuid,
  p_verified_road_distance_km numeric
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_offer public.product_offers%rowtype;
  v_area_limit numeric;
  v_order_id uuid;
begin
  if p_actor_id is null or p_offer_id is null or p_verified_road_distance_km is null
     or p_verified_road_distance_km <= 0 then
    raise exception 'Invalid offer acceptance request' using errcode='22023';
  end if;

  select buyer_id, product_id into v_offer.buyer_id, v_offer.product_id
  from public.product_offers where id=p_offer_id;
  if not found then raise exception 'Pending offer not found' using errcode='23514'; end if;

  perform pg_advisory_xact_lock(
    hashtextextended(v_offer.product_id::text || ':' || v_offer.buyer_id::text,0)
  );

  select * into v_offer from public.product_offers where id=p_offer_id for update;
  if not found or v_offer.status <> 'pending' then
    raise exception 'Pending offer not found' using errcode='23514';
  end if;

  if not (p_actor_id=v_offer.seller_id or
      (p_actor_id=v_offer.buyer_id and v_offer.counter_price is not null)) then
    raise exception 'Only the seller or the recipient of a counteroffer can accept'
      using errcode='42501';
  end if;

  if v_offer.delivery_service_area_id is null or v_offer.delivery_address is null
     or v_offer.delivery_latitude is null or v_offer.delivery_longitude is null then
    raise exception 'Buyer must resubmit this offer with a delivery address' using errcode='23514';
  end if;

  select a.max_road_distance_km into v_area_limit
  from public.service_areas a
  where a.id=v_offer.delivery_service_area_id and a.is_active
    and a.center is not null and a.max_road_distance_km is not null;

  if not found or p_verified_road_distance_km > v_area_limit then
    raise exception 'Delivery address is outside active service coverage' using errcode='23514';
  end if;

  perform pg_catalog.set_config('request.jwt.claim.sub',p_actor_id::text,true);
  perform pg_catalog.set_config('request.jwt.claim.role','authenticated',true);
  perform pg_catalog.set_config('kenza.delivery_verified','true',true);

  update public.product_offers set status='accepted'
  where id=p_offer_id and status='pending';

  insert into public.product_orders(
    product_id,source_offer_id,quantity,delivery_service_area_id,delivery_address,
    delivery_landmark,delivery_latitude,delivery_longitude,delivery_road_distance_km
  ) values (
    v_offer.product_id,p_offer_id,1,v_offer.delivery_service_area_id,v_offer.delivery_address,
    v_offer.delivery_landmark,v_offer.delivery_latitude,v_offer.delivery_longitude,
    p_verified_road_distance_km
  ) returning id into v_order_id;

  update public.product_orders set status='accepted' where id=v_order_id;
  return v_order_id;
end;
$$;

revoke all on function public.accept_product_offer_with_delivery(uuid,uuid,numeric) from public,anon,authenticated;
grant execute on function public.accept_product_offer_with_delivery(uuid,uuid,numeric) to service_role;
revoke execute on function public.accept_product_offer(uuid) from public,anon,authenticated;
