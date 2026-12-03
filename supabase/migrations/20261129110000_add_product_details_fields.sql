-- Adds optional structured listing-detail columns to public.products so the
-- add-product form can persist size, brand, material and defects, and the
-- product detail screen can display them.
--
-- TEST SUPABASE PROJECT ONLY: this migration targets the isolated
-- dev/supabase-test-environment Supabase project, not production.
-- All columns are nullable, so existing listings keep loading unchanged.
alter table public.products
  add column if not exists size text,
  add column if not exists brand text,
  add column if not exists material text,
  add column if not exists defects text;
