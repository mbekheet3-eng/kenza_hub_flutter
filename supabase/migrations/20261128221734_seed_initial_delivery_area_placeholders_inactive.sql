-- Seed Kenza's initially agreed delivery-area names as inactive placeholders.
-- Do not activate them until each polygon is sourced, checked, and approved.
INSERT INTO public.service_areas (
  name_ar, name_en, governorate, city, boundary, is_active
)
VALUES
  ('المعادي', 'Maadi', 'Cairo', 'Cairo', NULL, false),
  ('وسط البلد', 'Downtown', 'Cairo', 'Cairo', NULL, false),
  ('المنيل', 'Manial', 'Cairo', 'Cairo', NULL, false),
  ('الدقي', 'Dokki', 'Giza', 'Giza', NULL, false),
  ('العجوزة', 'Agouza', 'Giza', 'Giza', NULL, false),
  ('المهندسين', 'Mohandessin', 'Giza', 'Giza', NULL, false)
ON CONFLICT (lower(governorate), lower(city), lower(name_ar)) DO NOTHING;
