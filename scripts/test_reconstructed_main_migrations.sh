#!/usr/bin/env bash
set -euo pipefail

psql -v ON_ERROR_STOP=1 <<'SQL'
do $roles$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then execute 'create role anon'; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then execute 'create role authenticated'; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then execute 'create role service_role'; end if;
end;
$roles$;

drop table if exists public.products cascade;
drop table if exists public.messages cascade;
create table public.products (id uuid primary key);
create table public.messages (
  id uuid primary key,
  body text,
  sender_id uuid,
  read_at timestamptz
);

grant all on table public.products to authenticated, service_role;
grant all on table public.messages to authenticated, service_role;
SQL

psql -v ON_ERROR_STOP=1 -f supabase/migrations/20261130001622_add_product_details_fields.sql
psql -v ON_ERROR_STOP=1 -f supabase/migrations/20261130001627_restrict_message_updates_to_read_at.sql

psql -v ON_ERROR_STOP=1 <<'SQL'
do $verify$
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='products'
      and column_name='size' and is_nullable='YES'
  ) or not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='products'
      and column_name='brand' and is_nullable='YES'
  ) or not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='products'
      and column_name='material' and is_nullable='YES'
  ) or not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='products'
      and column_name='defects' and is_nullable='YES'
  ) then
    raise exception 'Product detail columns were not created as nullable';
  end if;

  if has_table_privilege('authenticated','public.messages','UPDATE')
     or not has_column_privilege('authenticated','public.messages','read_at','UPDATE')
     or has_column_privilege('authenticated','public.messages','body','UPDATE')
     or has_column_privilege('authenticated','public.messages','sender_id','UPDATE')
     or not has_table_privilege('service_role','public.messages','UPDATE') then
    raise exception 'messages privileges do not match read_at-only policy';
  end if;
end;
$verify$;
SQL

echo "PASS: reconstructed product details and message grant migrations"
