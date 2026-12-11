-- Server-side published-product counts per category.
--
-- The app used to fetch one row per published product and count
-- client-side, which silently stops at the PostgREST 1000-row cap:
-- subcategory counts/order would freeze once the catalogue passes
-- 1000 published products.
--
-- SECURITY INVOKER on purpose: the caller's RLS still applies, so
-- audience-restricted listings (e.g. women-only) are counted only
-- for viewers allowed to see them, exactly like the old query.
-- A SECURITY DEFINER version would leak those counts to everyone.
--
-- Applied to TEST first; PROD needs the owner's explicit approval.
-- The app falls back to the client-side count until this exists.
create or replace function public.published_product_counts_by_category()
returns table (category_id uuid, product_count bigint)
language sql stable security invoker set search_path = public as $$
  select p.category_id, count(*)::bigint
  from public.products p
  where p.status = 'published'
    and p.category_id is not null
  group by p.category_id;
$$;
revoke all on function public.published_product_counts_by_category() from public;
grant execute on function public.published_product_counts_by_category()
  to anon, authenticated;
