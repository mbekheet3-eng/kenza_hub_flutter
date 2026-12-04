-- Add the 15 category-expansion leaves decided 2026-12-04 (Vinted-level
-- granularity inside the existing 3 categories: clothes, shoes,
-- children-supplies). Additive only: no slug is renamed, no product is
-- moved, no existing row is changed.
--
-- New leaves sort after the existing real leaves of their parent
-- ("Other" stays last, same rule as 20261110233041 / 20261110233452).
-- Re-running is safe: ON CONFLICT (slug) DO NOTHING.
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
select p.id, a.name_ar, a.name_en, a.name_fr, a.slug,
       (select coalesce(max(c.sort_order), 0)
          from public.categories c
         where c.parent_id = p.id and c.slug not like '%-other')
       + row_number() over (partition by a.parent_slug order by a.seq),
       true
from additions a
join public.categories p on p.slug = a.parent_slug
on conflict (slug) do nothing;

-- Keep every "Other" option last within its parent.
update public.categories o
set sort_order = (
  select coalesce(max(c.sort_order), 0) + 1
  from public.categories c
  where c.parent_id = o.parent_id and c.id <> o.id
)
where o.is_active and o.slug like '%-other';

-- Fail this migration rather than leave any category with a missing French label.
do $$
begin
  if exists (
    select 1 from public.categories
    where name_fr is null or btrim(name_fr) = ''
  ) then
    raise exception 'Every category must have a non-empty French translation';
  end if;
end;
$$;

-- Fail loudly if any of the 15 leaves did not land (e.g. a parent slug
-- is missing on this database — the join above would otherwise skip
-- those rows silently). Do not silently ship a half-applied tree.
do $$
declare
  missing text;
begin
  select string_agg(a.slug, ', ' order by a.slug)
    into missing
    from (values
      ('clothes-women-jumpsuits'),
      ('clothes-women-blazers'),
      ('clothes-women-leggings'),
      ('clothes-women-coats'),
      ('clothes-men-polos'),
      ('clothes-men-chinos'),
      ('clothes-men-joggers'),
      ('clothes-men-blazers'),
      ('clothes-kids-jumpsuits'),
      ('clothes-kids-leggings'),
      ('shoes-women-wedges'),
      ('shoes-women-loafers'),
      ('shoes-kids-formal'),
      ('kids-toys-dolls'),
      ('kids-toys-board-games')
    ) as a(slug)
    left join public.categories c on c.slug = a.slug
   where c.slug is null;
  if missing is not null then
    raise exception 'Category expansion leaves missing after insert: %', missing;
  end if;
end;
$$;
