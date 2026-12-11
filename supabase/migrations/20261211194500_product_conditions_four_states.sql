-- Four seller-declared product conditions (owner decision 2026-12-11):
--   new / like_new / good_used / used_with_defect
-- The legacy value 'used' stays allowed so older listings remain readable
-- and older app versions keep working; new clients no longer offer it.
-- A listing declared used_with_defect must carry a written defect
-- description (the client additionally requires a defect photo).
--
-- IMPORTANT (rollout order): apply this migration to an environment
-- BEFORE shipping a client that offers the four states there. Until it
-- is applied, inserts/updates with like_new, good_used or
-- used_with_defect fail products_condition_check; the client surfaces a
-- clear message and never silently downgrades the declared condition
-- to legacy 'used'.

alter table public.products
  drop constraint if exists products_condition_check;

alter table public.products
  add constraint products_condition_check
  check (
    condition is null
    or condition in ('new', 'like_new', 'good_used', 'used_with_defect', 'used')
  );

alter table public.products
  drop constraint if exists products_defect_details_required;

alter table public.products
  add constraint products_defect_details_required
  check (
    condition is distinct from 'used_with_defect'
    or (
      defects is not null
      and length(btrim(defects)) >= 3
      and lower(btrim(defects)) not in (
        'لا يوجد', 'لايوجد', 'لا توجد', 'مفيش', 'مافيش', 'بدون عيوب',
        'none', 'no defects', 'no defect',
        'aucun', 'sans défaut', 'sans defaut'
      )
    )
  );

comment on column public.products.condition is
  'Seller-declared condition: new, like_new, good_used, used_with_defect; legacy used remains readable. Shown to the buyer before payment and used as the buyer-protection claim reference.';
