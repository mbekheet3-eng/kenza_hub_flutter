-- Batch favorite counts for منتجاتي: one RPC instead of one
-- get_favorite_count call per product (N+1 flooded mobile data and,
-- with no client timeout, held the whole screen on a spinner).
-- Same semantics as get_favorite_count: published products only.
-- Applied to TEST first; PROD needs the owner's explicit approval.
-- The client falls back to capped-concurrency single calls until then.

create or replace function public.get_favorite_counts(p_product_ids uuid[])
returns table (product_id uuid, favorite_count bigint)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id, count(f.id)
  from public.products p
  left join public.favorites f on f.product_id = p.id
  where p.id = any (p_product_ids)
    and p.status = 'published'
  group by p.id;
$$;

revoke all on function public.get_favorite_counts(uuid[]) from public;
grant execute on function public.get_favorite_counts(uuid[])
  to anon, authenticated;
