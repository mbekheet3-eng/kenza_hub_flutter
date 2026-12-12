-- Auctions list read path for the auctions screen (design approved
-- 2026-12-12). The auction tables stay closed to client roles
-- (reserve / proxy maxima are secrets); this SECURITY DEFINER RPC is
-- the only list door and returns the same public projection as
-- get_product_auction plus the product card fields.
--
-- Auctions are for rare / original pieces only; that rule is stated
-- in the client copy. There is no server-side rarity flag.
--
-- Applied to TEST first; PROD needs the owner's explicit approval
-- for this migration (and the base auction migration) plus flipping
-- Remote Config 'auctionsEnabled' (default off). Until then the
-- client hides every auction entry point and degrades to an empty
-- list where this function is absent.

create or replace function public.list_active_auctions(
  p_search text default null,
  p_category_ids uuid[] default null,
  p_ending_soon boolean default false,
  p_limit integer default 50
) returns jsonb
language sql stable security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(row_data order by ends_at asc), '[]'::jsonb)
    from (
      select a.ends_at,
             public.auction_public_json(a) || jsonb_build_object(
               'product_title', p.title,
               'product_condition', p.condition,
               'product_audience', p.audience,
               'product_category_id', p.category_id,
               'product_image_path', (
                 select pi.storage_path
                   from public.product_images pi
                  where pi.product_id = p.id
                  order by pi.sort_order asc, pi.created_at asc
                  limit 1
               )
             ) as row_data
        from public.product_auctions a
        join public.products p on p.id = a.product_id
       where a.status = 'active'
         and a.ends_at > now()
         and p.status = 'published'
         and public.auction_viewer_allowed(p.id)
         and (
           p_search is null
           or btrim(p_search) = ''
           or p.title ilike '%' || btrim(p_search) || '%'
         )
         and (
           p_category_ids is null
           or cardinality(p_category_ids) = 0
           or p.category_id = any (p_category_ids)
         )
         and (
           not coalesce(p_ending_soon, false)
           or a.ends_at <= now() + interval '24 hours'
         )
       order by a.ends_at asc
       limit least(greatest(coalesce(p_limit, 50), 1), 100)
    ) rows;
$$;
revoke all on function public.list_active_auctions(text, uuid[], boolean, integer)
  from public;
grant execute on function public.list_active_auctions(text, uuid[], boolean, integer)
  to anon, authenticated;
