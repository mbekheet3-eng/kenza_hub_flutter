-- Follow-up migration: allow the reserved-product guard to recognize bundle orders.
-- TEST first. Does not change overlapping reservation semantics or individual orders.
create or replace function public.guard_reserved_product_metadata()
returns trigger
language plpgsql
set search_path = ''
as $function$
declare
  v_valid_reservation_release boolean := false;
begin
  if old.reserved_by_order_id is not null then
    select
      (
        exists (
          select 1
          from public.product_orders o
          where o.id = old.reserved_by_order_id
            and o.product_id = old.id
            and o.seller_id = old.owner_id
            and o.status = 'accepted'
        )
        or exists (
          select 1
          from public.bundle_orders bo
          join public.bundle_order_items bi
            on bi.bundle_order_id = bo.id
          where bo.id = old.reserved_by_order_id
            and bi.product_id = old.id
            and bo.seller_id = old.owner_id
            and bo.status = 'accepted'
            and bi.variant_id is null
        )
      )
      and new.reserved_by_order_id is null
      and new.status = 'published'
      and new.quantity > old.quantity
      and new.condition is not distinct from old.condition
      and new.location is not distinct from old.location
    into v_valid_reservation_release;

    if (
      new.reserved_by_order_id is distinct from old.reserved_by_order_id
      or new.condition is distinct from old.condition
      or new.location is distinct from old.location
      or new.quantity is distinct from old.quantity
    ) and not v_valid_reservation_release then
      raise exception 'This listing is reserved by an accepted order and cannot be edited until the reservation ends'
        using errcode = '23514';
    end if;
  end if;
  return new;
end;
$function$;
