#!/usr/bin/env bash
set -euo pipefail

: "${PGHOST:=127.0.0.1}"
: "${PGPORT:=5432}"
: "${PGUSER:=postgres}"
: "${PGPASSWORD:=postgres}"
: "${PGDATABASE:=postgres}"
export PGHOST PGPORT PGUSER PGPASSWORD PGDATABASE

psql -v ON_ERROR_STOP=1 <<'SQL'
create extension if not exists pgcrypto;

create table public.categories (
  id uuid primary key default gen_random_uuid(),
  parent_id uuid references public.categories(id) on delete set null,
  name_ar text not null,
  name_en text not null,
  slug text not null unique,
  sort_order integer not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

insert into public.categories (name_ar, name_en, slug, sort_order, is_active)
values
  ('ملابس', 'Clothes', 'clothes', 1, true),
  ('أحذية', 'Shoes', 'shoes', 2, true),
  ('مستلزمات الأطفال', 'Children Supplies', 'children-supplies', 3, true),
  ('مستلزمات المنزل', 'Home Supplies', 'home-supplies', 4, true);
SQL

# Supabase applies each migration transactionally. Keep that behavior here because
# the category expansion uses a temporary translation table with ON COMMIT DROP.
for migration in \
  supabase/migrations/20261110200047_add_french_category_names.sql \
  supabase/migrations/20261110200304_require_all_category_translations.sql \
  supabase/migrations/20261110233041_expand_marketplace_category_tree.sql \
  supabase/migrations/20261110233452_fix_category_tree_sort_order.sql \
  supabase/migrations/20261204113634_add_category_expansion_leaves_20261204.sql \
  supabase/migrations/20261204113650_ensure_category_other_options_sort_last_20261204.sql
do
  {
    printf 'BEGIN;\n'
    cat "$migration"
    printf '\nCOMMIT;\n'
  } | psql -v ON_ERROR_STOP=1
done

# Validate the proposed Miscellaneous seed against the disposable database twice.
# The second run proves the slug-based upserts are idempotent.
psql -v ON_ERROR_STOP=1 -f supabase/migrations/20261126220749_add_miscellaneous_category.sql
psql -v ON_ERROR_STOP=1 -f supabase/migrations/20261126220749_add_miscellaneous_category.sql

psql -v ON_ERROR_STOP=1 <<'SQL'
do $$
begin
  if not exists (
    select 1 from public.categories
    where parent_id is null and slug = 'miscellaneous'
      and name_ar = 'متفرقات' and name_en = 'Miscellaneous'
      and name_fr = 'Divers'
  ) then
    raise exception 'Miscellaneous root category or translations are missing';
  end if;

  if (select count(*) from public.categories
      where slug in (
        'miscellaneous-books',
        'miscellaneous-office-equipment',
        'miscellaneous-tools-equipment',
        'miscellaneous-other'
      ) and parent_id = (select id from public.categories where slug = 'miscellaneous')) <> 4 then
    raise exception 'Miscellaneous child categories are incomplete';
  end if;
end;
$$;
SQL

psql -v ON_ERROR_STOP=1 <<'SQL'
do $$
begin
  if exists (
    select 1 from public.categories
    where name_fr is null or btrim(name_fr) = ''
  ) then
    raise exception 'A category has a missing French translation';
  end if;

  if not exists (
    select 1 from public.categories
    where slug = 'clothes-women-evening-dresses'
      and name_fr = 'Robes de soirée'
  ) then
    raise exception 'French translation for evening dresses is missing';
  end if;

  if not exists (
    select 1 from public.categories
    where slug = 'clothes-other-uniforms'
      and name_fr = 'Uniformes'
  ) then
    raise exception 'French translation for uniforms is missing';
  end if;

  if not exists (
    select 1 from public.categories
    where slug = 'home-furniture-other'
      and name_fr = 'Autres'
  ) then
    raise exception 'French fallback for Other categories is missing';
  end if;

  if not exists (
    select 1
    from public.categories child
    join public.categories parent on parent.id = child.parent_id
    where child.slug = 'clothes-women-evening-dresses'
      and parent.slug = 'clothes-women'
  ) then
    raise exception 'The nested women category hierarchy is incorrect';
  end if;
end;
$$;
SQL

psql -v ON_ERROR_STOP=1 <<'SQL'
do $category_expansion_check$
begin
  if (
    select count(*) from public.categories
    where slug in (
      'clothes-women-jumpsuits','clothes-women-blazers','clothes-women-leggings','clothes-women-coats',
      'clothes-men-polos','clothes-men-chinos','clothes-men-joggers','clothes-men-blazers',
      'clothes-kids-jumpsuits','clothes-kids-leggings',
      'shoes-women-wedges','shoes-women-loafers','shoes-kids-formal',
      'kids-toys-dolls','kids-toys-board-games'
    )
  ) <> 15 then
    raise exception 'Category expansion did not create all 15 leaves';
  end if;

  if exists (
    select 1
    from public.categories other_row
    where other_row.slug in (
      'clothes-kids-other','clothes-men-other','clothes-women-other',
      'kids-toys-other','shoes-kids-other','shoes-women-other'
    )
    and other_row.sort_order <= (
      select coalesce(max(sibling.sort_order), 0)
      from public.categories sibling
      where sibling.parent_id = other_row.parent_id
        and sibling.id <> other_row.id
    )
  ) then
    raise exception 'An Other category is not last after expansion';
  end if;
end;
$category_expansion_check$;
SQL

# متفرقات hobbies taxonomy: 32 seeded + open «أخرى» last; run twice
# to prove idempotency, then assert counts.
psql -v ON_ERROR_STOP=1 -f supabase/migrations/20261212180000_misc_hobbies_taxonomy.sql
psql -v ON_ERROR_STOP=1 -f supabase/migrations/20261212180000_misc_hobbies_taxonomy.sql

psql -v ON_ERROR_STOP=1 <<'SQL'
do $misc_taxonomy_check$
begin
  if (
    select count(*) from public.categories c
    join public.categories r on r.id = c.parent_id
    where r.slug = 'miscellaneous' and c.sort_order between 101 and 132
  ) <> 32 then
    raise exception 'Misc taxonomy did not seed 32 categories';
  end if;
  if (
    select sort_order from public.categories
    where slug = 'miscellaneous-other'
  ) <= (
    select coalesce(max(c.sort_order), 0) from public.categories c
    join public.categories r on r.id = c.parent_id
    where r.slug = 'miscellaneous' and c.slug <> 'miscellaneous-other'
  ) then
    raise exception 'miscellaneous-other is not last';
  end if;
end;
$misc_taxonomy_check$;
SQL

echo "Category migrations smoke test passed."
