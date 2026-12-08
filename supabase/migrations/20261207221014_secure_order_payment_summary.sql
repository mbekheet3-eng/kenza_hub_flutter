-- Replace the payment summary SECURITY DEFINER view with an invoker view.
-- Authenticated users can see only payment summary columns for their own orders.
begin;

drop policy if exists payments_select_order_participants on public.payments;
create policy payments_select_order_participants
on public.payments
for select
to authenticated
using (
  exists (
    select 1
    from public.product_orders o
    where o.id = payments.order_id
      and (o.buyer_id = auth.uid() or o.seller_id = auth.uid())
  )
);

grant select (
  order_id,
  product_price_cents,
  fee_cents,
  delivery_fee_cents,
  amount_cents,
  currency,
  status,
  created_at
) on public.payments to authenticated;

create or replace view public.order_payment_summary
with (security_invoker=true, security_barrier=true)
as
select
  o.id as order_id,
  o.payment_status,
  o.paid_at,
  o.delivery_sla_deadline,
  o.admin_review_required,
  p.product_price_cents,
  p.fee_cents,
  p.delivery_fee_cents,
  p.amount_cents,
  p.currency,
  p.status as attempt_status,
  p.created_at as attempt_created_at
from public.product_orders o
left join lateral (
  select
    pp.product_price_cents,
    pp.fee_cents,
    pp.delivery_fee_cents,
    pp.amount_cents,
    pp.currency,
    pp.status,
    pp.created_at
  from public.payments pp
  where pp.order_id = o.id
  order by pp.created_at desc
  limit 1
) p on true
where o.buyer_id = auth.uid() or o.seller_id = auth.uid();

grant select on public.order_payment_summary to authenticated;

commit;
