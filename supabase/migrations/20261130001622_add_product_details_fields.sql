-- Reconstructed source for the already-recorded MAIN migration version
-- 20261130001622_add_product_details_fields.
-- The original SQL file in the repository was labeled TEST-only and used a
-- different version. MAIN's ledger records this version, and read-only
-- inspection confirms these four nullable columns exist on public.products.
-- This file reproduces the verified deployed schema effect for clean installs.
alter table public.products
  add column if not exists size text,
  add column if not exists brand text,
  add column if not exists material text,
  add column if not exists defects text;

do $$
begin
  if exists (
    select 1
    from information_schema.columns
    where table_schema = 'public'
      and table_name = 'products'
      and column_name in ('size', 'brand', 'material', 'defects')
      and is_nullable <> 'YES'
  ) then
    raise exception 'Product detail columns must remain nullable';
  end if;
end;
$$;
