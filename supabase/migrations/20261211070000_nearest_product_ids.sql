-- Order published products nearest-first using the seller's pickup
-- coordinates. Coordinates never leave the server; only ids return.
create or replace function public.nearest_product_ids(
  p_latitude double precision,
  p_longitude double precision,
  p_limit integer default 20,
  p_offset integer default 0
) returns table (product_id uuid)
language sql stable security definer set search_path = public as $$
  select p.id
  from public.products p
  left join public.seller_pickup_addresses a on a.user_id = p.owner_id
  where p.status = 'published'
  order by
    case when a.latitude is null or a.longitude is null then 1 else 0 end,
    (a.latitude - p_latitude) ^ 2 + (a.longitude - p_longitude) ^ 2,
    p.created_at desc
  limit greatest(1, least(p_limit, 100))
  offset greatest(0, p_offset);
$$;
revoke all on function public.nearest_product_ids(double precision, double precision, integer, integer) from public;
grant execute on function public.nearest_product_ids(double precision, double precision, integer, integer) to anon, authenticated;
