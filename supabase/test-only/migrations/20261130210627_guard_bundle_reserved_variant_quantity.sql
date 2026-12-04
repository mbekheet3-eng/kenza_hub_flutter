-- Prevent direct edits to variant stock while an accepted bundle reserves it.
-- Stock updates performed by order status triggers remain allowed; this keeps
-- the existing single-order accept/restore path unchanged.
create or replace function public.guard_bundle_reserved_variant_quantity()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if new.quantity is distinct from old.quantity
     and pg_trigger_depth() = 1
     and exists (
       select 1
         from public.bundle_order_items bi
         join public.bundle_orders bo on bo.id = bi.bundle_order_id
        where bi.variant_id = old.id
          and bo.status = 'accepted'
     ) then
    raise exception 'Variant stock cannot be edited while an accepted bundle reserves it'
      using errcode = '23514';
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_guard_bundle_reserved_variant_quantity
  on public.product_variants;

create trigger trg_guard_bundle_reserved_variant_quantity
before update of quantity on public.product_variants
for each row
execute function public.guard_bundle_reserved_variant_quantity();
