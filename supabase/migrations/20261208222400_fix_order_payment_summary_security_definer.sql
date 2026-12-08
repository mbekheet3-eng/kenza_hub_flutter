-- Phase A fix (TEST first): order_payment_summary was created with
-- security_invoker=true, but `authenticated` has no grant on
-- public.payments (service_role/postgres only), so the view fails with
-- permission denied for every app user. Switch to the secure definer
-- pattern: the view runs as its owner (postgres, bypassing RLS on the
-- underlying tables) and the WHERE clause below is the access control:
-- only the order's buyer or seller (auth.uid()) can see a row, a third
-- party sees 0 rows, and anon has no grant at all.
-- Columns are unchanged from the previous definition and deliberately
-- exclude every internal gateway identifier (paymob_*/provider_* ids,
-- integration_id, merchant_order_id, last_error).

create or replace view public.order_payment_summary
with (security_invoker = false, security_barrier = true) as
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
where o.buyer_id = (select auth.uid())
   or o.seller_id = (select auth.uid());

revoke all on public.order_payment_summary from public, anon, authenticated;
grant select on public.order_payment_summary to authenticated;

-- Payment status is read only through the definer view above. Remove the
-- legacy column-level SELECT grants that let `authenticated` read
-- public.payments directly (safe columns only, RLS-scoped, but a second
-- read path around the view). service_role/postgres are unaffected.
revoke all on public.payments from public, anon, authenticated;
revoke select (order_id, product_price_cents, fee_cents, delivery_fee_cents,
               amount_cents, currency, status, created_at)
  on public.payments from authenticated;
