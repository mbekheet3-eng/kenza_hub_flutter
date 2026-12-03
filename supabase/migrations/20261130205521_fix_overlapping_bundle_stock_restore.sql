-- Restore stock from an accepted bundle even when another accepted bundle
-- depleted the remaining stock after this bundle reserved its share.
-- The reservation pointer represents the order that depleted the final unit;
-- it must not prevent restoring an earlier bundle's separately deducted units.
--
-- This is intentionally a guarded source patch against the immediately
-- preceding bundle-order migration. It is idempotent and aborts if the
-- expected source has drifted, rather than silently replacing unknown logic.

do $patch$
declare
  v_def text;
  v_old text := $old$
            update public.products
               set quantity = quantity + v_line.quantity,
                   status = case when reserved_by_order_id = old.id
                                 then 'published' else status end,
                   reserved_by_order_id = case when reserved_by_order_id = old.id
                                               then null else reserved_by_order_id end
             where id = v_line.product_id
               and (reserved_by_order_id = old.id
                    or (status = 'published' and reserved_by_order_id is null));
$old$;
  v_new text := $new$
            update public.products p
               set quantity = p.quantity + v_line.quantity,
                   status = case
                     when p.reserved_by_order_id = old.id
                       or (p.status = 'archived' and exists (
                         select 1
                           from public.bundle_orders other_order
                           join public.bundle_order_items other_item
                             on other_item.bundle_order_id = other_order.id
                          where other_order.id = p.reserved_by_order_id
                            and other_order.status = 'accepted'
                            and other_order.seller_id = p.owner_id
                            and other_item.product_id = p.id
                            and other_item.variant_id is null
                       ))
                     then 'published' else p.status end,
                   reserved_by_order_id = case
                     when p.reserved_by_order_id = old.id
                       or (p.status = 'archived' and exists (
                         select 1
                           from public.bundle_orders other_order
                           join public.bundle_order_items other_item
                             on other_item.bundle_order_id = other_order.id
                          where other_order.id = p.reserved_by_order_id
                            and other_order.status = 'accepted'
                            and other_order.seller_id = p.owner_id
                            and other_item.product_id = p.id
                            and other_item.variant_id is null
                       ))
                     then null else p.reserved_by_order_id end
             where p.id = v_line.product_id
               and (
                 p.reserved_by_order_id = old.id
                 or (p.status = 'published' and p.reserved_by_order_id is null)
                 or (p.status = 'archived' and exists (
                   select 1
                     from public.bundle_orders other_order
                     join public.bundle_order_items other_item
                       on other_item.bundle_order_id = other_order.id
                    where other_order.id = p.reserved_by_order_id
                      and other_order.status = 'accepted'
                      and other_order.seller_id = p.owner_id
                      and other_item.product_id = p.id
                      and other_item.variant_id is null
                 ))
               );
$new$;
  v_old_comment text := '      -- restore: a line is restored only if it was reserved by THIS' || E'\n' ||
                        '      -- bundle; a non-variant product that was archived returns to' || E'\n' ||
                        '      -- ''published'', one that was not reserved keeps its status.';
  v_new_comment text := '      -- restore: add back this bundle''s deducted quantity even when' || E'\n' ||
                        '      -- a later accepted bundle currently owns the depleted-stock' || E'\n' ||
                        '      -- pointer; publish the returned units and clear that pointer.';
begin
  v_def := pg_get_functiondef('public.validate_bundle_order_status_transition()'::regprocedure);

  if position(v_new in v_def) = 0 then
    if position(v_old in v_def) = 0 then
      raise exception 'Bundle stock-restore source drifted; refusing to patch';
    end if;
    v_def := replace(v_def, v_old, v_new);
  end if;

  v_def := replace(v_def, v_old_comment, v_new_comment);
  execute v_def;
end;
$patch$;
