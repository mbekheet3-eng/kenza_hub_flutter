-- Reconstructed source for the already-recorded MAIN migration version
-- 20261204113650_ensure_category_other_options_sort_last_20261204.
-- This is intentionally separate from the insert migration: each Other row
-- is moved after all of its siblings only after the 15 new leaves exist.
with target_other as (
  select
    other_row.id,
    coalesce(max(sibling.sort_order), 0) + 1 as next_sort_order
  from public.categories other_row
  left join public.categories sibling
    on sibling.parent_id = other_row.parent_id
   and sibling.id <> other_row.id
  where other_row.slug in (
    'clothes-kids-other',
    'clothes-men-other',
    'clothes-women-other',
    'kids-toys-other',
    'shoes-kids-other',
    'shoes-women-other'
  )
  group by other_row.id
)
update public.categories other_row
set sort_order = target_other.next_sort_order
from target_other
where other_row.id = target_other.id;

do $$
declare
  missing text;
begin
  select string_agg(expected.slug, ', ' order by expected.slug)
    into missing
  from (values
    ('clothes-kids-other'),
    ('clothes-men-other'),
    ('clothes-women-other'),
    ('kids-toys-other'),
    ('shoes-kids-other'),
    ('shoes-women-other')
  ) as expected(slug)
  left join public.categories c on c.slug = expected.slug
  where c.id is null;

  if missing is not null then
    raise exception 'Expected Other categories are missing: %', missing;
  end if;

  if exists (
    select 1
    from public.categories other_row
    where other_row.slug in (
      'clothes-kids-other',
      'clothes-men-other',
      'clothes-women-other',
      'kids-toys-other',
      'shoes-kids-other',
      'shoes-women-other'
    )
    and other_row.sort_order <= (
      select coalesce(max(sibling.sort_order), 0)
      from public.categories sibling
      where sibling.parent_id = other_row.parent_id
        and sibling.id <> other_row.id
    )
  ) then
    raise exception 'At least one Other category is not last in its parent';
  end if;
end;
$$;
