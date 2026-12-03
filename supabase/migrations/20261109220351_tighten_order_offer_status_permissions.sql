
drop policy "Order participants can update status" on public.product_orders;
create policy "Buyer can cancel pending or complete accepted order"
on public.product_orders for update to authenticated
using (
  (select auth.uid()) = buyer_id
  and status in ('pending','accepted')
)
with check (
  (select auth.uid()) = buyer_id
  and (
    (status = 'cancelled')
    or (status = 'completed')
  )
);

create policy "Seller can accept or reject pending order"
on public.product_orders for update to authenticated
using ((select auth.uid()) = seller_id and status = 'pending')
with check (
  (select auth.uid()) = seller_id
  and status in ('accepted','rejected')
);

drop policy "Offer participants can update offers" on public.product_offers;
create policy "Buyer can withdraw pending offer"
on public.product_offers for update to authenticated
using ((select auth.uid()) = buyer_id and status = 'pending')
with check ((select auth.uid()) = buyer_id and status = 'withdrawn');

create policy "Seller can respond to pending offer"
on public.product_offers for update to authenticated
using ((select auth.uid()) = seller_id and status = 'pending')
with check ((select auth.uid()) = seller_id and status in ('accepted','rejected'));
