-- Product view counting for seller stats.
-- Applied to TEST first; PROD needs the owner's explicit approval.
-- The client fails soft (views hidden, increment no-ops) until then.

alter table public.products
  add column if not exists view_count integer not null default 0
  check (view_count >= 0);

create or replace function public.increment_product_view(p_product_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.products
     set view_count = view_count + 1
   where id = p_product_id
     and status = 'published'
     and owner_id is distinct from (select auth.uid());
end;
$$;

revoke all on function public.increment_product_view(uuid) from public;
grant execute on function public.increment_product_view(uuid)
  to anon, authenticated;
