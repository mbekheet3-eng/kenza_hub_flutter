-- Kenza Paymob checkout — fixed pilot shipping fee
-- TEST / review migration only. Do not apply to LIVE.
--
-- Policy: charge EGP 70 (7000 piasters) once per shipment.
-- A bundled order that travels as ONE shipment is charged EGP 70 total,
-- not EGP 70 per product/line. Separate shipments each carry their own fee.
--
-- The existing payments_amount_sum_check already includes
-- delivery_fee_cents in amount_cents, so the server-side payment reservation
-- must snapshot 7000 piasters for each shipment before creating the Paymob
-- Intention. Never trust a client-supplied total.

begin;

alter table public.payments
  drop constraint if exists payments_delivery_fee_phase1_check;

alter table public.payments
  alter column delivery_fee_cents set default 7000;

alter table public.payments
  add constraint payments_delivery_fee_pilot_check
  check (delivery_fee_cents = 7000);

comment on column public.payments.delivery_fee_cents is
  'Pilot shipping fee: EGP 70 (7000 piasters) per shipment. One bundled order shipped together pays this once; separate shipments each pay once.';

commit;
