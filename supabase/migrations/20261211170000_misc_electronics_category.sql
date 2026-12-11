-- NOT APPLIED: needs محمد approval for TEST then PROD.
insert into public.categories (parent_id, name_ar, name_en, name_fr, slug, sort_order)
select id, 'إلكترونيات', 'Electronics', 'Électronique', 'miscellaneous-electronics', 5
from public.categories where slug = 'miscellaneous'
on conflict (slug) do nothing;
