-- Auctions are for individual single-item sales only: no Pro sellers
-- (inventory/bundle sellers), no variants, quantity exactly one.
-- App hides the option; this trigger is the server backstop.
create or replace function public.guard_auction_single_item()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_product public.products%rowtype;
begin
  select * into v_product from public.products where id = new.product_id;
  if not found then
    raise exception 'auction_product_not_found' using errcode = '23503';
  end if;
  if v_product.has_variants or v_product.quantity <> 1 then
    raise exception 'auction_single_item_only' using errcode = '23514';
  end if;
  if exists (
    select 1 from public.account_roles
    where user_id = new.seller_id
      and role = 'pro_seller'
      and is_active
  ) then
    raise exception 'auction_single_item_only' using errcode = '23514';
  end if;
  return new;
end;
$$;

drop trigger if exists guard_auction_single_item on public.product_auctions;
create trigger guard_auction_single_item
  before insert on public.product_auctions
  for each row execute function public.guard_auction_single_item();
