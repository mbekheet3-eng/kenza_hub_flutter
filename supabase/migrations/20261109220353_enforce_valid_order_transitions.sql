
drop policy "Buyer can cancel pending or complete accepted order" on public.product_orders;
create policy "Buyer can cancel pending order"
on public.product_orders for update to authenticated
using ((select auth.uid()) = buyer_id and status = 'pending')
with check ((select auth.uid()) = buyer_id and status = 'cancelled');

create policy "Buyer can complete accepted order"
on public.product_orders for update to authenticated
using ((select auth.uid()) = buyer_id and status = 'accepted')
with check ((select auth.uid()) = buyer_id and status = 'completed');
