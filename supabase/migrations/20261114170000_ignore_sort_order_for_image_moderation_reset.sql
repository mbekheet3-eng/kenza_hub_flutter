-- Reordering product images must not invalidate image moderation.
-- Any other image-row change resets moderation for every affected product.

create or replace function public.reset_product_moderation_after_image_change()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  affected_product_ids uuid[];
  affected_product_id uuid;
  affected_owner_id uuid;
begin
  if tg_op = 'UPDATE'
     and old.id is not distinct from new.id
     and old.product_id is not distinct from new.product_id
     and old.storage_path is not distinct from new.storage_path
     and old.alt_text is not distinct from new.alt_text
     and old.created_at is not distinct from new.created_at then
    -- No image content/ownership change: preserve moderation on reorder/no-op.
    return null;
  end if;

  if tg_op = 'DELETE' then
    affected_product_ids := array[old.product_id];
  elsif tg_op = 'UPDATE' and old.product_id is distinct from new.product_id then
    -- Moving an image affects both the product that lost it and the product
    -- that received it; neither product may retain stale moderation.
    affected_product_ids := array[old.product_id, new.product_id];
  else
    affected_product_ids := array[new.product_id];
  end if;

  foreach affected_product_id in array affected_product_ids loop
    if affected_product_id is null then
      continue;
    end if;

    select p.owner_id
      into affected_owner_id
    from public.products p
    where p.id = affected_product_id;

    -- During a product deletion cascade the parent row may no longer exist.
    if affected_owner_id is not null then
      update public.products
         set status = 'draft'
       where id = affected_product_id
         and status = 'published';

      insert into public.product_moderation (
        product_id, owner_id, status, result, reviewed_at, updated_at
      )
      values (
        affected_product_id, affected_owner_id, 'pending', null, null, now()
      )
      on conflict (product_id) do update
        set owner_id = excluded.owner_id,
            status = 'pending',
            result = null,
            reviewed_at = null,
            updated_at = now();
    end if;
  end loop;

  return null;
end;
$$;
