#!/usr/bin/env bash
set -euo pipefail

psql -v ON_ERROR_STOP=1 <<'SQL'
drop table if exists public.product_variants cascade;
create table public.product_variants (
  id uuid primary key,
  product_id uuid not null,
  color text,
  size text
);

insert into public.product_variants (id, product_id, color, size) values
  ('11111111-1111-4111-8111-111111111111','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Blue',null),
  ('22222222-2222-4222-8222-222222222222','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Red',null),
  ('33333333-3333-4333-8333-333333333333','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',null,'M');
SQL

psql -v ON_ERROR_STOP=1 -f supabase/migrations/20261203050000_normalize_product_variant_options.sql

psql -v ON_ERROR_STOP=1 <<'SQL'
do $verify$
begin
  if not exists (
    select 1 from pg_indexes
    where schemaname='public' and tablename='product_variants'
      and indexname='product_variants_unique_combination'
      and indexdef ilike '%lower(btrim(coalesce(color%'
  ) then
    raise exception 'Normalized unique index was not created';
  end if;

  begin
    insert into public.product_variants (id, product_id, color, size)
    values ('44444444-4444-4444-8444-444444444444',
            'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',' blue ',null);
    raise exception 'Expected normalized duplicate to be rejected';
  exception when unique_violation then
    null;
  end;

  begin
    insert into public.product_variants (id, product_id, color, size)
    values ('55555555-5555-4555-8555-555555555555',
            'cccccccc-cccc-4ccc-8ccc-cccccccccccc','  ',' ');
    raise exception 'Expected blank option row to be rejected';
  exception when check_violation then
    null;
  end;
end;
$verify$;
SQL

echo "PASS: normalized product variant uniqueness migration"
