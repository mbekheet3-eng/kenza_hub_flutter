
-- Tighten client write columns and make verification review transitions consistent.
revoke insert on public.seller_reviews from authenticated;
grant insert (order_id, buyer_id, seller_id, rating, comment)
  on public.seller_reviews to authenticated;

revoke insert on public.seller_verifications from authenticated;
grant insert (seller_id, verification_type)
  on public.seller_verifications to authenticated;

drop policy "Admins can review verification requests" on public.seller_verifications;
create policy "Admins can review verification requests"
on public.seller_verifications for update to authenticated
using (((select auth.jwt())->'app_metadata'->>'role') = 'admin')
with check (
  ((select auth.jwt())->'app_metadata'->>'role') = 'admin'
  and reviewed_by = (select auth.uid())
  and reviewed_at is not null
  and status in ('verified', 'rejected', 'revoked')
);

create or replace function public.set_seller_public_location_updated_at()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

revoke all on function public.set_seller_public_location_updated_at() from public, anon, authenticated;

create trigger trg_set_seller_public_location_updated_at
before update on public.seller_public_locations
for each row execute function public.set_seller_public_location_updated_at();
