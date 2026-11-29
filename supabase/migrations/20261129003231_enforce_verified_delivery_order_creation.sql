alter table public.product_orders drop constraint if exists product_orders_delivery_snapshot_check;
alter table public.product_orders add constraint product_orders_delivery_snapshot_check check (
 (delivery_service_area_id is null and delivery_address is null and delivery_latitude is null and delivery_longitude is null and delivery_road_distance_km is null)
 or
 (delivery_service_area_id is not null and delivery_address is not null
  and char_length(btrim(delivery_address)) between 5 and 500
  and delivery_latitude is not null and delivery_latitude between -90 and 90
  and delivery_longitude is not null and delivery_longitude between -180 and 180
  and delivery_road_distance_km is not null and delivery_road_distance_km > 0)
);

create or replace function public.require_verified_delivery_snapshot()
returns trigger language plpgsql set search_path='' as $$
begin
 if current_setting('kenza.delivery_verified',true) is distinct from 'true' then
   raise exception 'Delivery coverage must be verified by Kenza before creating an order' using errcode='42501';
 end if;
 if new.delivery_service_area_id is null or new.delivery_address is null
    or new.delivery_latitude is null or new.delivery_longitude is null
    or new.delivery_road_distance_km is null then
   raise exception 'Delivery address and verified route are required' using errcode='23514';
 end if;
 return new;
end; $$;

drop trigger if exists a_require_verified_delivery_snapshot on public.product_orders;
create trigger a_require_verified_delivery_snapshot
before insert on public.product_orders
for each row execute function public.require_verified_delivery_snapshot();

drop policy if exists "Buyers can create orders for published products" on public.product_orders;

create or replace function public.create_delivery_product_order(
 p_buyer_id uuid,p_product_id uuid,p_variant_id uuid,p_quantity integer,p_service_area_id uuid,
 p_delivery_address text,p_delivery_landmark text,p_delivery_latitude double precision,
 p_delivery_longitude double precision,p_delivery_road_distance_km numeric
) returns uuid language plpgsql security definer set search_path='' as $$
declare v_order_id uuid;
begin
 if p_buyer_id is null or p_product_id is null or p_service_area_id is null or p_delivery_address is null
 or char_length(btrim(p_delivery_address)) not between 5 and 500 or p_delivery_latitude is null
 or p_delivery_latitude not between -90 and 90 or p_delivery_longitude is null
 or p_delivery_longitude not between -180 and 180 or p_delivery_road_distance_km is null
 or p_delivery_road_distance_km<=0 then raise exception 'Invalid delivery snapshot' using errcode='22023'; end if;
 if not exists(select 1 from public.service_areas a where a.id=p_service_area_id and a.is_active
 and a.center is not null and a.max_road_distance_km is not null and p_delivery_road_distance_km<=a.max_road_distance_km)
 then raise exception 'Delivery area is inactive or route exceeds configured limit' using errcode='23514'; end if;
 perform pg_catalog.set_config('request.jwt.claim.sub',p_buyer_id::text,true);
 perform pg_catalog.set_config('request.jwt.claim.role','authenticated',true);
 perform pg_catalog.set_config('kenza.delivery_verified','true',true);
 insert into public.product_orders(product_id,variant_id,quantity,delivery_service_area_id,delivery_address,delivery_landmark,delivery_latitude,delivery_longitude,delivery_road_distance_km)
 values(p_product_id,p_variant_id,coalesce(p_quantity,1),p_service_area_id,btrim(p_delivery_address),nullif(btrim(p_delivery_landmark),''),p_delivery_latitude,p_delivery_longitude,p_delivery_road_distance_km)
 returning id into v_order_id;
 return v_order_id;
end; $$;
revoke all on function public.create_delivery_product_order(uuid,uuid,uuid,integer,uuid,text,text,double precision,double precision,numeric) from public,anon,authenticated;
grant execute on function public.create_delivery_product_order(uuid,uuid,uuid,integer,uuid,text,text,double precision,double precision,numeric) to service_role;
