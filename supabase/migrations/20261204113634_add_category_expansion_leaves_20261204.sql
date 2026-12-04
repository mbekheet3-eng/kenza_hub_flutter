-- Reconstructed source for the already-recorded MAIN migration version
-- 20261204113634_add_category_expansion_leaves_20261204.
-- The original applied SQL was not retained. This reproduces the verified
-- additive result: 15 new localized leaves, no product moves, no parent
-- changes. The six Other rows are ordered by the following migration
-- 20261204113650_ensure_category_other_options_sort_last_20261204.sql.

with additions(slug, parent_slug, name_ar, name_en, name_fr, seq) as (
  values
    ('clothes-women-jumpsuits', 'clothes-women', 'جمبسوت', 'Jumpsuits', 'Combinaisons', 1),
    ('clothes-women-blazers', 'clothes-women', 'بليزرات', 'Blazers', 'Blazers', 2),
    ('clothes-women-leggings', 'clothes-women', 'ليجنز', 'Leggings', 'Leggings', 3),
    ('clothes-women-coats', 'clothes-women', 'معاطف', 'Coats', 'Manteaux', 4),
    ('clothes-men-polos', 'clothes-men', 'بولو', 'Polo shirts', 'Polos', 1),
    ('clothes-men-chinos', 'clothes-men', 'تشينو', 'Chinos', 'Chinos', 2),
    ('clothes-men-joggers', 'clothes-men', 'جوجرز', 'Joggers', 'Joggers', 3),
    ('clothes-men-blazers', 'clothes-men', 'بليزرات', 'Blazers', 'Blazers', 4),
    ('clothes-kids-jumpsuits', 'clothes-kids', 'جمبسوت أطفال', 'Kids Jumpsuits', 'Combinaisons pour enfants', 1),
    ('clothes-kids-leggings', 'clothes-kids', 'ليجنز أطفال', 'Kids Leggings', 'Leggings pour enfants', 2),
    ('shoes-women-wedges', 'shoes-women', 'ويدجز', 'Wedges', 'Compensées', 1),
    ('shoes-women-loafers', 'shoes-women', 'لوفر حريمي', 'Women’s Loafers', 'Mocassins pour femmes', 2),
    ('shoes-kids-formal', 'shoes-kids', 'أحذية كلاسيك أطفال', 'Kids Formal Shoes', 'Chaussures habillées pour enfants', 1),
    ('kids-toys-dolls', 'kids-toys', 'عرايس ودمى', 'Dolls & Plush Toys', 'Poupées et peluches', 1),
    ('kids-toys-board-games', 'kids-toys', 'ألعاب لوحية وطاولة', 'Board Games', 'Jeux de société', 2)
)
insert into public.categories (parent_id, name_ar, name_en, name_fr, slug, sort_order, is_active)
select
  p.id,
  a.name_ar,
  a.name_en,
  a.name_fr,
  a.slug,
  (
    select coalesce(max(c.sort_order), 0)
    from public.categories c
    where c.parent_id = p.id
      and c.slug not like '%-other'
  ) + row_number() over (partition by a.parent_slug order by a.seq),
  true
from additions a
join public.categories p on p.slug = a.parent_slug
on conflict (slug) do nothing;

do $$
declare
  missing text;
begin
  select string_agg(expected.slug, ', ' order by expected.slug)
    into missing
  from (values
    ('clothes-women-jumpsuits', 'clothes-women'),
    ('clothes-women-blazers', 'clothes-women'),
    ('clothes-women-leggings', 'clothes-women'),
    ('clothes-women-coats', 'clothes-women'),
    ('clothes-men-polos', 'clothes-men'),
    ('clothes-men-chinos', 'clothes-men'),
    ('clothes-men-joggers', 'clothes-men'),
    ('clothes-men-blazers', 'clothes-men'),
    ('clothes-kids-jumpsuits', 'clothes-kids'),
    ('clothes-kids-leggings', 'clothes-kids'),
    ('shoes-women-wedges', 'shoes-women'),
    ('shoes-women-loafers', 'shoes-women'),
    ('shoes-kids-formal', 'shoes-kids'),
    ('kids-toys-dolls', 'kids-toys'),
    ('kids-toys-board-games', 'kids-toys')
  ) as expected(slug, parent_slug)
  left join public.categories c on c.slug = expected.slug
  left join public.categories p on p.id = c.parent_id and p.slug = expected.parent_slug
  where c.id is null or p.id is null
     or c.name_fr is null or btrim(c.name_fr) = '';

  if missing is not null then
    raise exception 'Category expansion verification failed: %', missing;
  end if;
end;
$$;
