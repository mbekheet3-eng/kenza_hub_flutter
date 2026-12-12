-- متفرقات — هوايات ومقتنيات: 33 subcategories in 6 display groups
-- (client-side grouping map in lib/data/category_labels.dart; the
-- categories table has no group column). Items 1-32 are seeded here;
-- item 33 reuses the existing miscellaneous-other leaf as the open
-- «أخرى — مش لاقي فئتك؟ اكتبها بنفسك» entry: the seller writes their
-- own category name into products.custom_category_name, which is shown
-- on the product page and matched by search_products.
-- Admin weekly review of custom names (read-only concept):
--   select lower(btrim(custom_category_name)) as name, count(*),
--          count(distinct owner_id) as sellers
--   from public.products where custom_category_name is not null
--   group by 1 order by 2 desc;
-- Repeated names can then be promoted to official categories with a
-- follow-up seed like this one. Purely additive and idempotent:
-- no deletes, no deactivations; legacy misc leaves (books, office
-- equipment, tools & equipment) stay active for existing listings.

insert into public.categories (
  parent_id, name_ar, name_en, name_fr, slug, sort_order, is_active
)
values (
  null, 'متفرقات', 'Miscellaneous', 'Divers', 'miscellaneous', 6, true
)
on conflict (slug) do nothing;

insert into public.categories (
  parent_id, name_ar, name_en, name_fr, slug, sort_order, is_active
)
select
  root.id, child.name_ar, child.name_en, child.name_fr,
  child.slug, child.sort_order, true
from public.categories as root
cross join (
  values
    ('عملات معدنية', 'Coins', 'Pièces de monnaie', 'miscellaneous-coins', 101),
    ('عملات ورقية وبنكنوت', 'Banknotes', 'Billets de banque', 'miscellaneous-banknotes', 102),
    ('طوابع وبريد', 'Stamps & Post', 'Timbres et poste', 'miscellaneous-stamps', 103),
    ('كروت تجميع', 'Trading Cards', 'Cartes à collectionner', 'miscellaneous-trading-cards', 104),
    ('وثائق وصور وخرائط وأفيشات', 'Documents, Photos, Maps & Posters', 'Documents, photos, cartes et affiches', 'miscellaneous-documents-photos', 105),
    ('ساعات قديمة وماركات', 'Vintage & Brand Watches', 'Montres anciennes et de marque', 'miscellaneous-vintage-watches', 106),
    ('سبح', 'Prayer Beads', 'Chapelets', 'miscellaneous-prayer-beads', 107),
    ('ولاعات وأقلام فاخرة', 'Luxury Lighters & Pens', 'Briquets et stylos de luxe', 'miscellaneous-lighters-pens', 108),
    ('نظارات قديمة', 'Vintage Eyeglasses', 'Lunettes anciennes', 'miscellaneous-vintage-eyeglasses', 109),
    ('ميداليات ونياشين وشارات', 'Medals, Orders & Badges', 'Médailles, ordres et insignes', 'miscellaneous-medals-badges', 110),
    ('أثاث أنتيك', 'Antique Furniture', 'Mobilier antique', 'miscellaneous-antique-furniture', 111),
    ('سجاد وكليم يدوي', 'Handmade Rugs & Kilims', 'Tapis et kilims faits main', 'miscellaneous-handmade-rugs', 112),
    ('فضيات ونحاسيات', 'Silverware & Copperware', 'Argenterie et cuivres', 'miscellaneous-silverware-copperware', 113),
    ('بورسلين وخزف وزجاج أنتيك', 'Antique Porcelain, Ceramics & Glass', 'Porcelaine, céramique et verre anciens', 'miscellaneous-porcelain-glass', 114),
    ('تحف وديكور ولوحات', 'Antiques, Decor & Paintings', 'Antiquités, décoration et tableaux', 'miscellaneous-antiques-decor-paintings', 115),
    ('علب وشكمجيات', 'Boxes & Caskets', 'Boîtes et coffrets', 'miscellaneous-boxes-caskets', 116),
    ('كاميرات وعدسات قديمة', 'Vintage Cameras & Lenses', 'Appareils photo et objectifs anciens', 'miscellaneous-vintage-cameras', 117),
    ('صوتيات قديمة', 'Vintage Audio', 'Audio vintage', 'miscellaneous-vintage-audio', 118),
    ('أجهزة وتقنية كلاسيك', 'Classic Devices & Tech', 'Appareils et tech classiques', 'miscellaneous-classic-tech', 119),
    ('أدوات علمية ومناظير', 'Scientific Instruments & Optics', 'Instruments scientifiques et optiques', 'miscellaneous-scientific-instruments', 120),
    ('أدوات مهن قديمة', 'Old Trade Tools', 'Outils de métiers anciens', 'miscellaneous-old-trade-tools', 121),
    ('كتب ومجلات وكوميكس نادرة', 'Rare Books, Magazines & Comics', 'Livres, magazines et comics rares', 'miscellaneous-rare-books-comics', 122),
    ('ألعاب فيديو كلاسيك', 'Retro Video Games', 'Jeux vidéo rétro', 'miscellaneous-retro-video-games', 123),
    ('ماكيتات ومجسمات وفيجرز', 'Models & Figures', 'Maquettes et figurines', 'miscellaneous-models-figures', 124),
    ('ألعاب لوحية وشطرنج', 'Board Games & Chess', 'Jeux de société et échecs', 'miscellaneous-board-games-chess', 125),
    ('تذكارات رياضية وسينمائية', 'Sports & Cinema Memorabilia', 'Souvenirs de sport et de cinéma', 'miscellaneous-memorabilia', 126),
    ('آلات موسيقية', 'Musical Instruments', 'Instruments de musique', 'miscellaneous-musical-instruments', 127),
    ('أحجار ومعادن للهواة', 'Stones & Minerals', 'Pierres et minéraux', 'miscellaneous-stones-minerals', 128),
    ('دراجات كلاسيك', 'Classic Bicycles', 'Vélos classiques', 'miscellaneous-classic-bicycles', 129),
    ('صيد وتخييم ورياضة هواة', 'Fishing, Camping & Hobby Sports', 'Pêche, camping et sports de loisir', 'miscellaneous-fishing-camping-sports', 130),
    ('حرف وخامات هواة', 'Hobby Crafts & Materials', 'Artisanat et matériaux de loisir', 'miscellaneous-hobby-crafts', 131),
    ('تقنية وهوايات حديثة', 'Modern Hobby Tech', 'Tech de loisir moderne', 'miscellaneous-modern-hobby-tech', 132)
) as child(name_ar, name_en, name_fr, slug, sort_order)
where root.slug = 'miscellaneous'
on conflict (slug) do update set
  parent_id = excluded.parent_id,
  name_ar = excluded.name_ar,
  name_en = excluded.name_en,
  name_fr = excluded.name_fr,
  sort_order = excluded.sort_order,
  is_active = true;

-- Item 33: open «أخرى» always sorts last under متفرقات.
insert into public.categories (
  parent_id, name_ar, name_en, name_fr, slug, sort_order, is_active
)
select root.id, 'أخرى', 'Other', 'Autres', 'miscellaneous-other', 199, true
from public.categories as root
where root.slug = 'miscellaneous'
on conflict (slug) do update set
  parent_id = excluded.parent_id,
  sort_order = excluded.sort_order,
  is_active = true;

-- Seller-written category name for the open «أخرى» entry (nullable,
-- already present in TEST/PROD; kept here so fresh databases match).
do $$
begin
  if to_regclass('public.products') is not null then
    execute 'alter table public.products '
      'add column if not exists custom_category_name text';
  end if;
end;
$$;
