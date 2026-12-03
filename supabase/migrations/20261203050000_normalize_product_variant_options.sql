-- Normalize variant option keys consistently with the Flutter form.
-- The TEST database was checked for whitespace-only rows and normalized duplicates
-- before this migration; both checks returned zero affected rows.
drop index if exists public.product_variants_unique_combination;
create unique index product_variants_unique_combination
  on public.product_variants (
    product_id,
    lower(btrim(coalesce(color, ''))),
    lower(btrim(coalesce(size, '')))
  );

-- A stock row must describe at least a color or a size. Empty/whitespace-only
-- strings are not meaningful options and must not bypass the table constraint.
alter table public.product_variants
  drop constraint if exists product_variants_color_or_size;

alter table public.product_variants
  add constraint product_variants_color_or_size
  check (
    nullif(btrim(coalesce(color, '')), '') is not null
    or nullif(btrim(coalesce(size, '')), '') is not null
  );
