-- Prevent online orders from being marked delivered before verified payment,
-- and COD orders from being completed before authenticated cash collection.
begin;

create or replace function public.enforce_checkout_fulfillment_payment()
returns trigger
language plpgsql
set search_path=''
as $function$
begin
  if old.status='accepted' and new.status='delivered'
     and new.fulfillment_method='kenza_shipping'
     and new.checkout_payment_method in ('card','wallet','instapay')
     and new.payment_status is distinct from 'paid' then
    raise exception 'online_payment_required_before_delivery' using errcode='23514';
  end if;

  if old.status='delivered' and new.status='completed'
     and new.fulfillment_method='kenza_shipping'
     and new.checkout_payment_method='cash_on_delivery'
     and new.cash_collection_status is distinct from 'collected' then
    raise exception 'cash_collection_required_before_completion' using errcode='23514';
  end if;

  return new;
end;
$function$;

revoke execute on function public.enforce_checkout_fulfillment_payment()
  from public,anon,authenticated;

drop trigger if exists trg_20_enforce_checkout_fulfillment_payment
  on public.product_orders;
create trigger trg_20_enforce_checkout_fulfillment_payment
before update of status on public.product_orders
for each row execute function public.enforce_checkout_fulfillment_payment();

commit;
