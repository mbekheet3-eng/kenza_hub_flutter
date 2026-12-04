-- Normalize variant option keys consistently with the Flutter form.
-- MAIN was read-only checked on 2026-12-04: one variant row, zero whitespace-only
-- option rows, and zero normalized duplicate groups. The migration is also
-- exercised against a disposable PostgreSQL fixture in CI.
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
